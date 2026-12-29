#!/usr/bin/env python3
"""Apply the Cosmopolitan patches to a copy of Lean's src/ (cpp/src). Re-runnable: starts from the
pristine file in lean4/src each time and fails loudly if a pattern is missing."""
import os, shutil, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + '/'
S, D = R + 'lean4/src/', R + 'cpp/src/'

def edit(path, *subs):
    s = open(S + path).read()
    for old, new in subs:
        if s.count(old) != 1:
            sys.exit(f'{path}: pattern found {s.count(old)} times: {old[:70]!r}')
        s = s.replace(old, new)
    open(D + path, 'w').write(s)

edit('runtime/io.cpp',
 ('#ifndef LEAN_WINDOWS\n#ifndef __APPLE__\n#include <sys/syscall.h>\n#include <linux/fs.h> // RENAME_NOREPLACE\n#endif\n#endif\n',
  '#ifndef LEAN_WINDOWS\n#if defined(__COSMOPOLITAN__)\n#include <cosmo.h>\n#elif !defined(__APPLE__)\n#include <sys/syscall.h>\n#include <linux/fs.h> // RENAME_NOREPLACE\n#endif\n#endif\n'),
 ('    // glibc 2.26 does not yet have `renameat2` (2.28+)\n    bool ok = syscall(',
  '''#if defined(__COSMOPOLITAN__)
    // Cosmopolitan has no portable `renameat2`. `link` fails atomically if the target exists;
    // directories cannot be hard-linked, so they (and file systems without links) check first.
    bool ok;
    struct stat st_to;
    if (link(from_str, to_str) == 0) {
        ok = unlink(from_str) == 0;
    } else if (errno == EEXIST) {
        ok = false;
    } else if (lstat(to_str, &st_to) == 0) {
        errno = EEXIST;
        ok = false;
    } else {
        ok = rename(from_str, to_str) == 0;
    }
#else
    // glibc 2.26 does not yet have `renameat2` (2.28+)
    bool ok = syscall('''),
 ('RENAME_NOREPLACE) == 0;\n#endif\n', 'RENAME_NOREPLACE) == 0;\n#endif\n#endif\n'),
 ('#elif defined(LEAN_EMSCRIPTEN)\n    // See https://emscripten.org',
  '''#elif defined(__COSMOPOLITAN__)
    char buf[PATH_MAX];
    char const * exe = GetProgramExecutableName();
    if (!exe) return io_result_mk_error("failed to locate application");
    // The tools are links to one file in `bin/`: follow links from elsewhere, but keep the name
    // of a link to a sibling, so that `lake` is reported as `bin/lake`.
    std::string p(exe);
    for (int i = 0; i < 40; i++) {
        ssize_t n = readlink(p.c_str(), buf, sizeof(buf) - 1);
        if (n < 0) break;
        buf[n] = 0;
        if (!strchr(buf, '/')) break;
        if (buf[0] == '/') { p = buf; continue; }
        size_t slash = p.rfind('/');
        p = (slash == std::string::npos ? std::string() : p.substr(0, slash + 1)) + buf;
    }
    size_t slash = p.rfind('/');
    std::string dir = slash == std::string::npos ? "." : slash == 0 ? "/" : p.substr(0, slash);
    if (!realpath(dir.c_str(), buf))
        return io_result_mk_error("failed to locate application");
    return io_result_mk_ok(mk_string(std::string(buf) + "/" + (slash == std::string::npos ? p : p.substr(slash + 1))));
#elif defined(LEAN_EMSCRIPTEN)
    // See https://emscripten.org'''),
)

edit('runtime/process.cpp',
 ('#elif defined(LEAN_EMSCRIPTEN)\n    tid = 0;', '#elif defined(__COSMOPOLITAN__)\n    tid = gettid();\n#elif defined(LEAN_EMSCRIPTEN)\n    tid = 0;'),
)

edit('runtime/compact.cpp',
 ('#elif !defined(LEAN_WINDOWS)\n#include <link.h>', '#elif !defined(LEAN_WINDOWS) && !defined(__COSMOPOLITAN__)\n#include <link.h>'),
 ('#else\n    // Linux: use dl_iterate_phdr',
  '#elif defined(__COSMOPOLITAN__)\n    // Static executable at a fixed address: one library.\n    extern char exe_start[] __asm__("__executable_start");\n    libs.push_back({reinterpret_cast<size_t>(exe_start), ""});\n#else\n    // Linux: use dl_iterate_phdr'),
)

edit('library/dynlib.cpp',
 ('#else\n#include <dlfcn.h>\n#endif',
  '''#else
#include <dlfcn.h>
#endif
#ifdef __COSMOPOLITAN__
// see library/cosmo_dl.cpp
extern "C" void * lean_cosmo_dlopen(char const * path);
extern "C" void * lean_cosmo_dlsym(void * handle, char const * name);
extern "C" char const * lean_cosmo_dlerror();
#define dlopen(path, flags) lean_cosmo_dlopen(path)
#define dlsym lean_cosmo_dlsym
#define dlerror lean_cosmo_dlerror
#define dlclose(h) ((void)(h))
#endif'''),
)

edit('library/ir_interpreter.cpp',
 ('void * lookup_symbol_in_cur_exe(char const * sym) {\n#ifdef LEAN_WINDOWS',
  '#ifdef __COSMOPOLITAN__\nextern "C" void * lean_cosmo_dlsym(void * handle, char const * name);\n#endif\nvoid * lookup_symbol_in_cur_exe(char const * sym) {\n#ifdef __COSMOPOLITAN__\n    return lean_cosmo_dlsym(nullptr, sym);\n#elif defined(LEAN_WINDOWS)'),
)
edit('runtime/uv/signal.cpp', ('        case 29: signum = SIGIO; break;\n', '#ifdef SIGIO // Cosmopolitan omits it: its number differs between hosts\n        case 29: signum = SIGIO; break;\n#endif\n'))
shutil.copy(R + 'patches/cosmo_dl.cpp', D + 'library/cosmo_dl.cpp')
print('patched')
