# Crusoe bootstrap

This directory contains the scripts that build Crusoe's first cross-toolchain. It is an early step toward Crusoe Linux; it does not build a bootable system.

## Build

Run `./build` from this directory. It runs the scripts in `prechroot/` in order:

1. Binutils
2. Zstandard, used by GCC
3. GCC pass 1, a temporary cross-compiler used to build glibc
4. Linux userspace headers (7.3.6)
5. glibc (2.44), configured for Linux 7.3.6 and newer
6. GCC pass 2, the full cross-compiler

Both GCC passes run on Fedora and build programs for Crusoe. Pass 2 can be used to build Crusoe programs from Fedora.

The scripts that build the chroot environment will be kept separately from these cross-toolchain steps.

## Build files

- `var/cache` stores downloaded source archives.
- `var/cross` contains the cross-compiler, Binutils, and the Crusoe headers and libraries used to build programs.
- `var/host-tools` contains tools needed while building the cross-compiler.
- `var/work` holds source and build files during a run. Successful runs remove their work directory; failed runs keep it for inspection. Set `CRUSOE_WORK` to choose a work directory.

Each run recreates `var/cross` and `var/host-tools`.
