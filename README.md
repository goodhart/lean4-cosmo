# lean4-cosmo

Patches and build scripts for running the [Lean 4](https://github.com/leanprover/lean4) toolchain on
[Cosmopolitan Libc](https://github.com/jart/cosmopolitan). The goal is one arm64 toolchain folder that runs
on both Linux and macOS (Apple silicon).

**Status: works on arm64 Linux. Never run on macOS.** Experimental and unofficial; not affiliated with the
Lean or Cosmopolitan projects. The code was written with Claude (Anthropic).

Target: Lean v4.38.0-rc2, commit `f0762daa887268d43a6198ba4c4eed7f8e3ad59b`, built with cosmocc 5.1.0.

| | arm64 Linux | macOS |
|---|---|---|
| `lean`, `lake`, `leanir`, `leanchecker`, `leanexport` in one executable | works | not tested |
| Rebuild all 2,890 core modules | 2,889 byte-identical to the official release | not tested |
| `precompileModules` plugins, `lean_exe` | works | not tested |
| Build time of a real project | 6 to 12% slower than the official build | not tested |

[NOTES.md](NOTES.md) explains the design, the problems found, the measurements and the known gaps.

## Layout

- `patches/`: the commits for Lean itself (`lean4/`, also the
  [`cosmopolitan` branch](https://github.com/goodhart/lean4/tree/cosmopolitan) of a Lean fork), changes to libuv, mimalloc, OpenSSL and cosmocc's linker
  script, and the combined entry point (`multicall.cpp`)
- `scripts/`: the build
- `wrappers/`: the wrappers that stand in for `clang`, `leanc`, `llvm-ar` and `leantar`
- `test/`, `mac-test.sh`: checks to run on a packaged toolchain

## Build

On x86-64 Linux with curl, git, unzip, zstd, patch, python3, gcc, make and perl, and about 20 GB of disk:

```sh
scripts/setup.sh      # download and patch everything
scripts/deps.sh       # GMP and OpenSSL
scripts/uv.sh         # libuv
scripts/cadical.sh    # CaDiCaL
scripts/cpp.sh        # Lean's C++ runtime and kernel
xargs -P2 -I{} scripts/genone.sh {} < gen/modules   # official lean compiles its own sources to C
scripts/cc.sh         # compile that C
scripts/link.sh       # writes build/link/lean.ape
```

The steps were run as separate stages on two machines. From a clean copy, everything up to `cpp.sh` has been
re-run, and `genone.sh` and `cc.sh` on a sample of modules. A full build in one pass has not been.

Packaging is still manual. The toolchain folder is the official release's `lib/lean` (`.olean`, `.ilean`,
`.ir`), `include` and `src`, with: `bin/lean` replaced by `lean.ape` and the other tools as symbolic links to
it, the `wrappers/` wrappers in `bin/`, a trimmed cosmocc in `libexec/cosmocc`, the official `leantar`
binaries in `libexec/leantar/{linux,macos}-arm64`, and static libraries rebuilt from the objects above.

## License

[Apache 2.0](LICENSE), the same as Lean. The `.patch` and `.diff` files contain excerpts of the projects they
change, which keep their own licenses: libuv and mimalloc (MIT), OpenSSL (Apache 2.0) and Cosmopolitan (ISC).
