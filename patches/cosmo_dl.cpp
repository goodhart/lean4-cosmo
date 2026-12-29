/*
Symbol lookup and plugin loading for Lean built with Cosmopolitan Libc.

A Cosmopolitan binary is static, so there is no dynamic symbol table for the interpreter's
`dlsym(RTLD_DEFAULT, ..)` and no host `dlopen` that could bind a plugin to it. This file provides
both, without the host's dynamic linker, so that the same plugin file works on Linux and macOS:

* `lean_cosmo_symtab` is a sorted name -> address table generated at link time (see mksymtab.py).
* Plugins are arm64 relocatable ELF objects (`ld -r` output). They are mapped near the executable,
  relocated against the table and previously loaded plugins, and made executable.
*/
#include <cosmo.h>
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <string>
#include <unordered_map>
#include <vector>

/* Cosmopolitan's elf.h lacks most static relocation types (values from the AArch64 ELF ABI). */
#undef R_AARCH64_ABS64
#define R_AARCH64_ABS64 257
#undef R_AARCH64_ABS32
#define R_AARCH64_ABS32 258
#undef R_AARCH64_PREL64
#define R_AARCH64_PREL64 260
#undef R_AARCH64_PREL32
#define R_AARCH64_PREL32 261
#undef R_AARCH64_LD_PREL_LO19
#define R_AARCH64_LD_PREL_LO19 273
#undef R_AARCH64_ADR_PREL_LO21
#define R_AARCH64_ADR_PREL_LO21 274
#undef R_AARCH64_ADR_PREL_PG_HI21
#define R_AARCH64_ADR_PREL_PG_HI21 275
#undef R_AARCH64_ADR_PREL_PG_HI21_NC
#define R_AARCH64_ADR_PREL_PG_HI21_NC 276
#undef R_AARCH64_ADD_ABS_LO12_NC
#define R_AARCH64_ADD_ABS_LO12_NC 277
#undef R_AARCH64_LDST8_ABS_LO12_NC
#define R_AARCH64_LDST8_ABS_LO12_NC 278
#undef R_AARCH64_TSTBR14
#define R_AARCH64_TSTBR14 279
#undef R_AARCH64_CONDBR19
#define R_AARCH64_CONDBR19 280
#undef R_AARCH64_JUMP26
#define R_AARCH64_JUMP26 282
#undef R_AARCH64_CALL26
#define R_AARCH64_CALL26 283
#undef R_AARCH64_LDST16_ABS_LO12_NC
#define R_AARCH64_LDST16_ABS_LO12_NC 284
#undef R_AARCH64_LDST32_ABS_LO12_NC
#define R_AARCH64_LDST32_ABS_LO12_NC 285
#undef R_AARCH64_LDST64_ABS_LO12_NC
#define R_AARCH64_LDST64_ABS_LO12_NC 286
#undef R_AARCH64_LDST128_ABS_LO12_NC
#define R_AARCH64_LDST128_ABS_LO12_NC 299
#undef R_AARCH64_ADR_GOT_PAGE
#define R_AARCH64_ADR_GOT_PAGE 311
#undef R_AARCH64_LD64_GOT_LO12_NC
#define R_AARCH64_LD64_GOT_LO12_NC 312

extern "C" {
struct lean_cosmo_sym { char const * name; void * addr; };
/* Core symbols, always visible. */
extern lean_cosmo_sym const lean_cosmo_symtab[] __attribute__((weak));
extern uint64_t const lean_cosmo_symtab_size __attribute__((weak));
/* Symbols of the other tools in the binary (Lake, ...). Only visible to the tool that initializes
   them: the interpreter must not call native code whose module was never initialized. */
extern lean_cosmo_sym const lean_cosmo_symtab_lake[] __attribute__((weak));
extern uint64_t const lean_cosmo_symtab_lake_size __attribute__((weak));
bool lean_cosmo_lake_visible = false;
void __register_frame(void const *);
}

namespace {
struct plugin {
    std::string path;
    char * base;
    size_t size;
    std::unordered_map<std::string, void *> syms;
};

pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
std::vector<plugin *> g_plugins;
thread_local std::string g_error;
thread_local bool g_has_error = false;

void set_error(char const * fmt, ...) {
    char buf[2048];
    va_list va;
    va_start(va, fmt);
    vsnprintf(buf, sizeof(buf), fmt, va);
    va_end(va);
    g_error = buf;
    g_has_error = true;
}

void * search(lean_cosmo_sym const * tab, uint64_t n, char const * name) {
    uint64_t lo = 0, hi = n;
    while (lo < hi) {
        uint64_t mid = (lo + hi) / 2;
        int c = strcmp(name, tab[mid].name);
        if (c == 0) return tab[mid].addr;
        if (c < 0) hi = mid; else lo = mid + 1;
    }
    return nullptr;
}

void * lookup_global(char const * name) {
    if (&lean_cosmo_symtab_size)
        if (void * p = search(lean_cosmo_symtab, lean_cosmo_symtab_size, name)) return p;
    if (lean_cosmo_lake_visible && &lean_cosmo_symtab_lake_size)
        if (void * p = search(lean_cosmo_symtab_lake, lean_cosmo_symtab_lake_size, name)) return p;
    for (plugin * p : g_plugins) {
        auto it = p->syms.find(name);
        if (it != p->syms.end()) return it->second;
    }
    return nullptr;
}

/* Target of calls to functions that no loaded code defines. The official toolchain binds lazily, so
   an unresolved function only matters when it is called. */
void missing_symbol() {
    static char const msg[] = "\nlean: plugin called a function that is not defined in this toolchain. Aborting.\n";
    write(2, msg, sizeof(msg) - 1);
    abort();
}

struct layout { size_t off; };

inline size_t align_up(size_t x, size_t a) { return a > 1 ? (x + a - 1) & ~(a - 1) : x; }

bool fits(int64_t v, int bits) { int64_t m = int64_t(1) << (bits - 1); return v >= -m && v < m; }

constexpr size_t page = 65536; // multiple of both hosts' page sizes and of Cosmopolitan's granularity

/* Reserve memory within ADRP reach (4 GiB) of the executable, as close to it as possible. */
char * map_near(size_t size) {
    static uintptr_t next = 0;
    extern char end[] __asm__("_end");
    // Start right after the executable: its C++ runtime is linked last, so calls into it from plugins
    // are then within reach of a direct branch (128 MiB) and need no veneer.
    if (!next) next = align_up(reinterpret_cast<uintptr_t>(end) + page, page);
    uintptr_t limit = 0x800000000ull + (uintptr_t(3) << 30);
    while (next + size < limit) {
        uintptr_t want = next;
        next += align_up(size, page) + page;
        void * p = mmap(reinterpret_cast<void *>(want), size, PROT_READ | PROT_WRITE,
                        MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) continue;
        if (reinterpret_cast<uintptr_t>(p) == want) return static_cast<char *>(p);
        munmap(p, size);
    }
    return nullptr;
}

plugin * load(char const * path, char const * file, size_t file_size) {
    auto eh = reinterpret_cast<Elf64_Ehdr const *>(file);
    if (file_size < sizeof(*eh) || memcmp(eh->e_ident, "\177ELF", 4) != 0 || eh->e_ident[EI_CLASS] != ELFCLASS64) {
        set_error("%s: not a Lean plugin for this toolchain (expected an arm64 relocatable ELF object); "
                  "delete the build output and rebuild it with this toolchain", path);
        return nullptr;
    }
    if (eh->e_type != ET_REL || eh->e_machine != EM_AARCH64) {
        set_error("%s: this toolchain loads arm64 relocatable objects, but this is a native shared "
                  "library; rebuild it with this toolchain", path);
        return nullptr;
    }
    auto sh = reinterpret_cast<Elf64_Shdr const *>(file + eh->e_shoff);
    size_t shnum = eh->e_shnum ? eh->e_shnum : sh[0].sh_size;
    if (eh->e_shoff + shnum * sizeof(*sh) > file_size) { set_error("%s: truncated file", path); return nullptr; }
    char const * shstr = file + sh[eh->e_shstrndx == SHN_XINDEX ? sh[0].sh_link : eh->e_shstrndx].sh_offset;

    // Layout: [executable sections | veneers] [everything else | GOT | common]
    std::vector<size_t> off(shnum, SIZE_MAX);
    size_t cur = 0;
    auto is_eh = [&](size_t i) { return strcmp(shstr + sh[i].sh_name, ".eh_frame") == 0; };
    for (size_t i = 0; i < shnum; i++)
        if ((sh[i].sh_flags & SHF_ALLOC) && (sh[i].sh_flags & SHF_EXECINSTR)) {
            cur = align_up(cur, sh[i].sh_addralign); off[i] = cur; cur += sh[i].sh_size;
        }

    Elf64_Shdr const * symsh = nullptr;
    for (size_t i = 0; i < shnum; i++) if (sh[i].sh_type == SHT_SYMTAB) symsh = &sh[i];
    if (!symsh) { set_error("%s: no symbol table", path); return nullptr; }
    auto syms = reinterpret_cast<Elf64_Sym const *>(file + symsh->sh_offset);
    size_t nsyms = symsh->sh_size / sizeof(Elf64_Sym);
    char const * str = file + sh[symsh->sh_link].sh_offset;

    cur = align_up(cur, 16);
    size_t veneer_off = cur;
    size_t nundef = 0;
    for (size_t i = 1; i < nsyms; i++) if (syms[i].st_shndx == SHN_UNDEF) nundef++;
    cur += nundef * 16;
    size_t text_size = align_up(cur, page);
    cur = text_size;
    size_t eh_frame = SIZE_MAX, eh_frame_size = 0;
    for (size_t i = 0; i < shnum; i++)
        if ((sh[i].sh_flags & SHF_ALLOC) && !(sh[i].sh_flags & SHF_EXECINSTR)) {
            if (sh[i].sh_flags & SHF_TLS) {
                if (sh[i].sh_size == 0) continue;
                set_error("%s: thread-local variables in plugins are not supported", path);
                return nullptr;
            }
            cur = align_up(cur, sh[i].sh_addralign); off[i] = cur; cur += sh[i].sh_size;
            if (is_eh(i)) { eh_frame = off[i]; eh_frame_size = sh[i].sh_size; cur += 8; }
        }
    cur = align_up(cur, 8);
    size_t got_off = cur;
    cur += nsyms * 8;
    std::vector<size_t> common(nsyms, 0);
    for (size_t i = 1; i < nsyms; i++)
        if (syms[i].st_shndx == SHN_COMMON) {
            cur = align_up(cur, syms[i].st_value ? syms[i].st_value : 16);
            common[i] = cur; cur += syms[i].st_size;
        }
    size_t total = align_up(cur, page);
    char * base = map_near(total);
    if (!base) { set_error("%s: cannot map %zu bytes near the executable: %s", path, total, strerror(errno)); return nullptr; }
    for (size_t i = 0; i < shnum; i++)
        if (off[i] != SIZE_MAX && sh[i].sh_type != SHT_NOBITS) {
            if (sh[i].sh_offset + sh[i].sh_size > file_size) { munmap(base, total); set_error("%s: truncated file", path); return nullptr; }
            memcpy(base + off[i], file + sh[i].sh_offset, sh[i].sh_size);
        }

    // Resolve symbols
    std::vector<uintptr_t> val(nsyms, 0);
    std::vector<size_t> veneer(nsyms, SIZE_MAX);
    size_t nv = 0;
    auto pl = new plugin{path, base, total, {}};
    std::string missing_data;
    std::vector<bool> missing(nsyms, false);
    for (size_t i = 1; i < nsyms; i++) {
        Elf64_Sym const & s = syms[i];
        char const * name = str + s.st_name;
        int bind = ELF64_ST_BIND(s.st_info);
        if (s.st_shndx == SHN_UNDEF) {
            veneer[i] = nv++;
            void * p = lookup_global(name);
            if (!p && bind != STB_WEAK) { missing[i] = true; p = reinterpret_cast<void *>(missing_symbol); }
            val[i] = reinterpret_cast<uintptr_t>(p);
        } else if (s.st_shndx == SHN_ABS) {
            val[i] = s.st_value;
        } else if (s.st_shndx == SHN_COMMON) {
            val[i] = reinterpret_cast<uintptr_t>(base + common[i]);
        } else {
            size_t sec = s.st_shndx;
            if (sec >= shnum || off[sec] == SIZE_MAX) continue;
            val[i] = reinterpret_cast<uintptr_t>(base + off[sec] + s.st_value);
        }
        if (s.st_shndx != SHN_UNDEF && (bind == STB_GLOBAL || bind == STB_WEAK) && *name)
            pl->syms.emplace(name, reinterpret_cast<void *>(val[i]));
    }

    auto fail = [&](char const * what, uint32_t type, size_t symi) -> plugin * {
        set_error("%s: %s (relocation %u, symbol '%s')", path, what, type, str + syms[symi].st_name);
        munmap(base, total); delete pl; return nullptr;
    };

    for (size_t r = 0; r < shnum; r++) {
        if (sh[r].sh_type != SHT_RELA || sh[r].sh_info >= shnum || off[sh[r].sh_info] == SIZE_MAX) continue;
        char * sec = base + off[sh[r].sh_info];
        auto rel = reinterpret_cast<Elf64_Rela const *>(file + sh[r].sh_offset);
        for (size_t k = 0, n = sh[r].sh_size / sizeof(*rel); k < n; k++) {
            uint32_t type = ELF64_R_TYPE(rel[k].r_info);
            size_t si = ELF64_R_SYM(rel[k].r_info);
            char * loc = sec + rel[k].r_offset;
            int64_t P = reinterpret_cast<int64_t>(loc);
            int64_t S = static_cast<int64_t>(val[si]) + rel[k].r_addend;
            uint32_t ins; memcpy(&ins, loc, 4);
            auto put = [&](uint32_t v) { memcpy(loc, &v, 4); };
            auto lo12 = [&](int shift) { put((ins & ~(0xfffu << 10)) | (((S & 0xfff) >> shift) << 10)); };
            bool is_call = type == R_AARCH64_CALL26 || type == R_AARCH64_JUMP26;
            if (missing[si] && !is_call && missing_data.find(str + syms[si].st_name) == std::string::npos)
                (missing_data += " ") += str + syms[si].st_name;
            switch (type) {
            case R_AARCH64_NONE: break;
            case R_AARCH64_ABS64: memcpy(loc, &S, 8); break;
            case R_AARCH64_ABS32: { int32_t v = S; memcpy(loc, &v, 4); break; }
            case R_AARCH64_PREL64: { int64_t v = S - P; memcpy(loc, &v, 8); break; }
            case R_AARCH64_PREL32: {
                int64_t v = S - P;
                if (!fits(v, 32)) return fail("PREL32 out of range", type, si);
                int32_t w = v; memcpy(loc, &w, 4); break;
            }
            case R_AARCH64_CALL26: case R_AARCH64_JUMP26: {
                int64_t v = S - P;
                if (!fits(v, 28)) {
                    if (veneer[si] == SIZE_MAX || rel[k].r_addend) return fail("branch out of range", type, si);
                    // ldr x16, #8; br x16; .quad target
                    char * t = base + veneer_off + veneer[si] * 16;
                    uint32_t code[2] = {0x58000050u, 0xd61f0200u};
                    memcpy(t, code, 8); memcpy(t + 8, &S, 8);
                    v = reinterpret_cast<int64_t>(t) - P;
                    if (!fits(v, 28)) return fail("plugin too large", type, si);
                }
                put((ins & 0xfc000000u) | ((v >> 2) & 0x03ffffffu));
                break;
            }
            case R_AARCH64_CONDBR19: case R_AARCH64_LD_PREL_LO19: {
                int64_t v = S - P;
                if (!fits(v, 21)) return fail("branch out of range", type, si);
                put((ins & ~(0x7ffffu << 5)) | (((v >> 2) & 0x7ffff) << 5)); break;
            }
            case R_AARCH64_TSTBR14: {
                int64_t v = S - P;
                if (!fits(v, 16)) return fail("branch out of range", type, si);
                put((ins & ~(0x3fffu << 5)) | (((v >> 2) & 0x3fff) << 5)); break;
            }
            case R_AARCH64_ADR_PREL_LO21: {
                int64_t v = S - P;
                if (!fits(v, 21)) return fail("ADR out of range", type, si);
                put((ins & 0x9f00001fu) | ((v & 3) << 29) | (((v >> 2) & 0x7ffff) << 5)); break;
            }
            case R_AARCH64_ADR_GOT_PAGE:
            case R_AARCH64_LD64_GOT_LO12_NC: {
                char * slot = base + got_off + si * 8;
                memcpy(slot, &val[si], 8);
                S = reinterpret_cast<int64_t>(slot);
                if (type == R_AARCH64_LD64_GOT_LO12_NC) { lo12(3); break; }
                [[fallthrough]];
            }
            case R_AARCH64_ADR_PREL_PG_HI21: case R_AARCH64_ADR_PREL_PG_HI21_NC: {
                int64_t v = (S & ~int64_t(0xfff)) - (P & ~int64_t(0xfff));
                if (!fits(v, 33)) {
                    if (syms[si].st_shndx == SHN_UNDEF && val[si] == 0) v = 0; // weak undefined
                    else return fail("ADRP out of range", type, si);
                }
                v >>= 12;
                put((ins & 0x9f00001fu) | ((v & 3) << 29) | (((v >> 2) & 0x7ffff) << 5)); break;
            }
            case R_AARCH64_ADD_ABS_LO12_NC: case R_AARCH64_LDST8_ABS_LO12_NC: lo12(0); break;
            case R_AARCH64_LDST16_ABS_LO12_NC: lo12(1); break;
            case R_AARCH64_LDST32_ABS_LO12_NC: lo12(2); break;
            case R_AARCH64_LDST64_ABS_LO12_NC: lo12(3); break;
            case R_AARCH64_LDST128_ABS_LO12_NC: lo12(4); break;
            default: return fail("unsupported relocation", type, si);
            }
        }
    }
    if (!missing_data.empty()) {
        // Data (or function pointers) cannot be bound lazily; same behavior as the system linkers.
        set_error("%s: undefined symbol:%s", path, missing_data.substr(0, 1500).c_str());
        munmap(base, total); delete pl; return nullptr;
    }

    if (text_size) {
        __builtin___clear_cache(base, base + text_size);
        if (mprotect(base, text_size, PROT_READ | PROT_EXEC) != 0) {
            set_error("%s: cannot make plugin code executable: %s", path, strerror(errno));
            munmap(base, total); delete pl; return nullptr;
        }
        __builtin___clear_cache(base, base + text_size);
    }
    if (eh_frame != SIZE_MAX && eh_frame_size) {
        // LLVM libunwind's __register_frame takes one FDE at a time.
        char * p = base + eh_frame, * e = p + eh_frame_size;
        while (p + 4 <= e) {
            uint32_t len; memcpy(&len, p, 4);
            if (len == 0 || len == 0xffffffffu) break;
            uint32_t id; memcpy(&id, p + 4, 4);
            if (id != 0) __register_frame(p);
            p += 4 + len;
        }
    }
    for (size_t i = 0; i < shnum; i++)
        if (sh[i].sh_type == SHT_INIT_ARRAY && off[i] != SIZE_MAX) {
            auto f = reinterpret_cast<void (**)()>(base + off[i]);
            for (size_t k = 0; k < sh[i].sh_size / 8; k++) if (f[k]) f[k]();
        }
    return pl;
}
}

/* Lake is linked into the executable. Loading `libLake_shared` (which Lake requests as a plugin)
   makes its symbols visible instead; this handle stands for it. */
static char g_lake_handle;

extern "C" void * lean_cosmo_dlopen(char const * path) {
    g_has_error = false;
    char const * bn = strrchr(path, '/');
    if (strncmp(bn ? bn + 1 : path, "libLake_shared.", 15) == 0) {
        lean_cosmo_lake_visible = true;
        return &g_lake_handle;
    }
    char * real = realpath(path, nullptr);
    if (!real) { set_error("%s: %s", path, strerror(errno)); return nullptr; }
    std::string rp(real);
    free(real);
    pthread_mutex_lock(&g_lock);
    for (plugin * p : g_plugins) if (p->path == rp) { pthread_mutex_unlock(&g_lock); return p; }
    void * result = nullptr;
    int fd = open(rp.c_str(), O_RDONLY | O_CLOEXEC);
    struct stat st;
    if (fd < 0 || fstat(fd, &st) != 0) {
        set_error("%s: %s", rp.c_str(), strerror(errno));
    } else {
        std::vector<uint64_t> buf((st.st_size + 7) / 8 + 1);
        char * b = reinterpret_cast<char *>(buf.data());
        size_t got = 0;
        while (got < static_cast<size_t>(st.st_size)) {
            ssize_t r = read(fd, b + got, st.st_size - got);
            if (r < 0 && errno == EINTR) continue;
            if (r <= 0) break;
            got += r;
        }
        if (got != static_cast<size_t>(st.st_size)) {
            set_error("%s: read failed: %s", rp.c_str(), strerror(errno));
        } else if (plugin * p = load(rp.c_str(), b, got)) {
            g_plugins.push_back(p);
            result = p;
        }
    }
    if (fd >= 0) close(fd);
    pthread_mutex_unlock(&g_lock);
    return result;
}

extern "C" void * lean_cosmo_dlsym(void * handle, char const * name) {
    pthread_mutex_lock(&g_lock);
    void * r = nullptr;
    if (!handle) {
        r = lookup_global(name);
    } else if (handle == &g_lake_handle) {
        if (&lean_cosmo_symtab_lake_size)
            r = search(lean_cosmo_symtab_lake, lean_cosmo_symtab_lake_size, name);
    } else {
        auto p = static_cast<plugin *>(handle);
        auto it = p->syms.find(name);
        if (it != p->syms.end()) r = it->second;
    }
    if (!r) set_error("undefined symbol: %s", name); else g_has_error = false;
    pthread_mutex_unlock(&g_lock);
    return r;
}

extern "C" char const * lean_cosmo_dlerror() {
    if (!g_has_error) return nullptr;
    g_has_error = false;
    return g_error.c_str();
}
