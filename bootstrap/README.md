# Crusoe bootstrap

These scripts build the first tools and prepare an early Crusoe filesystem. This is still a foundation: it is not a bootable system or a complete build environment.

## Run the build

From the project directory, run:

```bash
./bootstrap/build
```

The build runs the `prechroot/` steps first. They build tools that run on Fedora and create programs for Crusoe:

1. Binutils
2. Zstandard, which GCC uses
3. GCC pass 1, a temporary compiler used to build glibc
4. Linux userspace headers (7.3.7)
5. glibc (2.44), configured for Linux 7.3.7 and newer
6. GCC pass 2, the cross-compiler for building Crusoe programs on Fedora

Next, the `chroot/` steps build an initial set of Crusoe tools and libraries and install them under `var/chroot`:

1. Linux userspace headers (7.3.7)
2. glibc (2.44)
3. Bash (5.3), with `/bin/sh` linked to `/bin/bash`
4. Coreutils (9.12)
5. Sed (4.10)
6. PCRE2 (10.49), used by Grep for `-P`
7. Grep (3.12), with `-P` support
8. Binutils (2.47)
9. Zstandard (1.6.0)
10. GCC (16.2.0), with C and C++ compilers

These programs are built on Fedora to run inside the chroot tree. The tree is separate from the sysroot used by the Fedora cross-compiler, and it is not yet a complete environment for building Crusoe packages.

## Build files

- `var/cache` holds downloaded source archives.
- `var/cross` holds the Fedora cross-compiler and the Crusoe headers and libraries it uses.
- `var/chroot` is the filesystem tree being prepared for the chroot environment.
- `var/host-tools` holds helper tools and libraries used while building the cross-compiler.
- `var/work` holds source and build files while a step runs. Successful builds remove their work directory; failed builds keep it for inspection. Set `CRUSOE_WORK` to choose a work directory.

Each run rebuilds `var/cross` and `var/host-tools`. It keeps `var/chroot` and installs or replaces files there.
