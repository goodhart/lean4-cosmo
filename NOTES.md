# Lean 4 on Cosmopolitan Libc: work log

One Lean v4.38.0-rc2 toolchain (commit f0762daa887268d43a6198ba4c4eed7f8e3ad59b) for macOS on Apple
silicon and arm64 Linux. Built 2026-12-28 with cosmocc 5.1.0 (GCC 16.2).

## Status

Tested on every push by GitHub Actions: one package, built on x86-64 Linux, runs on both systems.

| | arm64 Linux | macOS 26, Apple silicon |
|---|---|---|
| `lean` and `lake`, importing Init and Std | works | works |
| Tasks, processes, files, locks, deep recursion | same as official | same as official |
| Native plugins (`precompileModules`) | works | works |
| `lean_exe`, with and without `supportInterpreter` | works | works |
| `lean --version` | 21 ms | 70 ms |
| Rebuild all core modules | 20,216 of 20,218 files identical to the official release | not tested |
| A larger project (44 jobs) | passes, 135 s | not tested |

The rebuild of all core modules was done before plugins became native libraries.

## How it works

- **One executable.** `lean`, `lake`, `leanir`, `leanchecker` and `leanexport` are links to one static
  207 MB file that picks the tool by name (`patches/multicall.cpp`).
- **Symbol lookup.** The interpreter finds native code through `dlsym`, which a static binary lacks. A
  sorted table of about 285,000 names is linked in instead (`scripts/mksymtab.py`). Lake's symbols are
  hidden from plain `lean`, because its modules are not initialized there.
- **Plugins** (`precompileModules`) are the host's own shared libraries, `.so` or `.dylib`, loaded with
  `cosmo_dlopen` (`src/library/cosmo_dl.cpp` in `patches/lean4/`). The host's linker cannot see the symbols of a
  static executable, so `lib/lean/libleanshared.{so,dylib}` defines them as absolute symbols. That works because
  the executable is always loaded at the same address.
- **C compiler.** `bin/clang` and `bin/leanc` are scripts. `-c` compiles twice: with a trimmed cosmocc GCC from
  `libexec/` for programs, and with the host's `cc` for plugins. The host object is kept in a section of the first
  one, like a fat LTO object. `-shared` links the host objects with the host's `cc`.
- **The x28 rule.** Cosmopolitan's arm64 code keeps the thread pointer in register x28. Plugins that call it are
  compiled with `-ffixed-x28`.
- **Platform.** `System.Platform` reports the system at run time: `isLinux` with target
  `aarch64-unknown-linux-cosmo`, or `isOSX` with `arm64-apple-darwin-cosmo`. Lake then keeps native files of the
  two systems apart. `.olean` files do not depend on the platform, but modules that import precompiled ones are
  rebuilt when the system changes, so use a build folder per system.

## Results

- **Generated C.** The official `lean` compiled its own sources to C, so stage0 was not needed. Its
  output matches the official release: 17,326 of 17,328 files.
- **Self-build.** The new toolchain re-elaborated all 2,890 core modules in an arm64 Linux VM (about 6 minutes,
  4 cores). 20,216 of 20,218 outputs (.olean, .ir, .ilean, C) are byte-identical. The other two
  belong to `Leanc`, which embeds build paths. Repeated on the final, relinked binary (sha256
  dafb53c8...) with the same result.
- **macOS loader rules, checked from Linux.** Every executable in `bin/` and `libexec/` meets the
  segment rules in the Apple silicon loader source (`scripts/check-loader-rules.py`): 16 KB alignment,
  no writable and executable memory, no overlaps.
- **.olean files are platform-neutral.** The official x86-64 and arm64 Linux releases ship identical sets.
- **Behavior.** Tasks, processes, files, locks and the stack overflow message match the official build. The
  language server starts and reports errors. `lean_exe` works, with and without `supportInterpreter`.

Speed in an arm64 Linux VM, official and new builds run back to back:

| | Official | This toolchain |
|---|---|---|
| Certificate-checking project (44 jobs, `precompileModules`) | 126.6 s | 134.7 to 141.2 s with the first plugin loader, 135.1 s with native plugins |
| Elaborating 30 `Lean.Meta` modules, two runs | 9.9 s, 9.1 s | 9.0 s, 10.4 s |
| `lean --version` | 21 ms | 21 ms |

The gap on that project is 6 to 12%. Tried without a clear gain: Clang instead of GCC for plugins, newer
arm64 atomics, loading plugins closer to the runtime, 2 MB memory pages. Cause not found.

## Native compilation: the choice

- cosmocc for programs and the host's `cc` for plugins: **chosen.** cosmocc adds 347 MB.
- Clang: the same speed as GCC on that project, so an APE build of it was not pursued.
- No `precompileModules`: not measured here.

## Problems and fixes

- **Crash at startup.** OpenSSL detects CPU features by running instructions that may trap, which crashed
  under Cosmopolitan. It now asks the system (`openssl-armcap.patch`).
- **libuv** has no Cosmopolitan backend. Added one based on `poll` (`uv-cosmo.c`). Missing: source-specific
  multicast, and IPv6 addresses with an interface name (`fe80::1%en0`).
- **Rename without overwrite** has no portable system call. Files use link and unlink; directories are
  checked first, which leaves a small race.
- **Linker layout.** Constants sit in their own segment, so that the macOS loader copies 146 MB of code
  at each start and maps the rest. Needs a one-line change to cosmocc's `aarch64.lds`.

## Known gaps

- arm64 only.
- Only the toolchain's own programs can load plugins. A `lean_exe` with `supportInterpreter` cannot.
- C code in plugins must not call back into Lean through a system library that uses x28 itself, such as a
  callback from `qsort`, or from a thread that the plugin created.
- C++ exceptions cannot pass through plugin code.
- FFI libraries must be built with this toolchain's `leanc`, or be host shared libraries that do not call Lean.
- Not included: `lean-beam`, `con-leche`, `con-ron`, `leanchecker-paranoid`.
- `lake comparator` and `lake check` need a sandbox that Lake only knows for macOS and Linux, so here they
  need `--inadvisably-no-sandbox`.
- Mathlib has not been tried.

## macOS notes

- The first start compiles a small loader with Apple's `cc` (Xcode command line tools).
- `lean` copies its 146 MB of code into memory at every start. That takes about 50 ms.
- Only macOS 26 has been tested.
