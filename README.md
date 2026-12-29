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

- `patches/`: the commits for Lean itself (`lean4/`, also a branch of a [Lean fork](https://github.com/goodhart/lean4)),
  changes to libuv, mimalloc, OpenSSL and cosmocc's linker script, and the combined entry point (`multicall.cpp`)
- `scripts/`: the build
- `wrappers/`: the scripts that stand in for `clang`, `leanc`, `llvm-ar` and `leantar`
- `test/`: tests for a packaged toolchain (`run.sh`) and for native plugins alone (`native-plugin/`)

## Build

On x86-64 Linux with curl, git, unzip, zstd, patch, python3, gcc, make, perl, rsync, clang and lld, and about 25 GB of
disk:

```sh
scripts/build.sh      # writes toolchain/
test/run.sh toolchain # on arm64 Linux or macOS
```

`scripts/build.sh` lists the individual steps, and `scripts/env.sh` holds the versions. The
[workflow](.github/workflows/build.yml) runs both on GitHub.

The toolchain needs a C compiler (`cc`) on the machine it runs on: for loading plugins on Linux, and on macOS also for
the first start.

## License

[Apache 2.0](LICENSE), the same as Lean. The `.patch` and `.diff` files contain excerpts of the projects they
change, which keep their own licenses: libuv and mimalloc (MIT), OpenSSL (Apache 2.0) and Cosmopolitan (ISC).
