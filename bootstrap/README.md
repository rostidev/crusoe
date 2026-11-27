# Crusoe bootstrap

This directory builds the early cross-toolchain foundation for Crusoe Linux. Crusoe is intended to become a regular Linux distribution, likely RPM-based; this bootstrap is not an LFS build. LFS is useful technical advice, not the project specification.

## Current build

Run `./build` from this directory. It invokes the steps in `prechroot/` sequentially to prepare the cross-toolchain and other prerequisites for creating the chroot environment. A later `chroot/` directory will hold steps that build and populate the chroot environment itself. Keeping these directories separate distinguishes preparation for the chroot from its construction.

1. Create the target sysroot skeleton using `/usr`-merged symlinks.
2. Install Linux userspace API headers (currently Linux 7.3.6).
3. Build target Binutils.
4. Build host Zstandard for GCC's LTO compression support.
5. Build GCC pass 1, before target glibc is available.
6. Build glibc 2.44, configured for a Linux 7.3.6 minimum kernel.
7. Build the full cross GCC after glibc.

The versions and SHA-256 checksums are pinned in `versions`.

## Toolchain terms

GCC pass 1 is a Fedora-hosted compiler that targets Crusoe. It has no target libc or C++ runtime yet, so it is configured minimally to build glibc.

The current `gcc-pass2` is also hosted on Fedora, but it builds the full C and C++ cross compiler and target runtime libraries against the completed glibc sysroot. It is useful for building Crusoe programs from Fedora. It is **not** a GCC executable that runs on Crusoe; a target-native compiler and Binutils remain future work.

GCC's target runtime libraries are installed under the cross-tool prefix (`var/cross`), not packaged into a completed Crusoe root filesystem. They will need to be staged or packaged for the target system when that system is assembled.

## Build artifacts and cleanup

- `var/cache`: downloaded source archives, checked against the pinned checksums.
- `var/sysroot`: target headers, glibc, and the target directory skeleton; it is not yet a complete root filesystem.
- `var/cross`: Fedora-runnable Crusoe cross-toolchain and its target runtime libraries.
- `var/host-tools`: host-side build dependencies such as Zstandard.
- `var/work/run-N`: source and build trees for one bootstrap run. A successful `./build` removes its run directory; a failed run retains it for investigation. Set `CRUSOE_WORK` to choose a work directory explicitly.

`./build` starts by deleting `var/sysroot`, `var/cross`, and `var/host-tools`, then recreates them. Bootstrap stages run sequentially; parallelism is used only within individual package builds.

## Still to build

This bootstrap does not yet create Crusoe's RPM package set or a complete target root. A later stage must establish how target packages and runtime libraries are staged, then build the target-native toolchain and remaining system. The current cross GCC can support host-side cross-compilation in the meantime.
