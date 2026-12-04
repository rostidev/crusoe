# Crusoe bootstrap

These scripts build Crusoe's cross-toolchain and start its base filesystem. The result is not bootable or a complete package build environment.

## Run the build

From the project directory, run:

```bash
./bootstrap/build
```

The build host must be x86_64. The `prechroot/` steps build host tools and a cross-compiler for Crusoe:

1. Zstandard, used by Binutils and GCC
2. Binutils
3. GCC pass 1, a temporary compiler used to build glibc
4. Linux userspace headers (7.3.7)
5. glibc (2.44), configured for Linux kernel 7.3.7 or later
6. GCC pass 2, the cross-compiler for building Crusoe programs on the build host

Next, the `chroot/` steps create the limited install layout and empty mount-point directories, then cross-compile Crusoe tools and libraries into `var/chroot`:

1. The limited filesystem layout and mount-point directories for `/dev`, `/proc`, `/sys`, `/run`, `/bootstrap/sources`, and `/bootstrap/inchroot`
2. Linux userspace headers (7.3.7)
3. glibc (2.44)
4. Bash (5.3), with `/bin/sh` linked to `/bin/bash`
5. Coreutils (9.12)
6. Sed (4.10)
7. PCRE2 (10.49), used by Grep for `-P`
8. Grep (3.12), with `-P` support
9. Gawk (5.4.2), installed as both `gawk` and `awk`
10. Findutils (4.11.0), providing `find`, `locate`, `updatedb`, and `xargs`
11. Diffutils (3.12), providing `diff`, `cmp`, `diff3`, and `sdiff`
12. Patch (2.8.1), for applying source patches
13. GNU gzip (1.15)
14. XZ Utils (5.8.4), including `liblzma`
15. Zstandard (1.6.0), used by Binutils, GCC, and Tar
16. GNU Tar (1.35), with gzip, XZ Utils, and Zstandard available for compression
17. Binutils (2.47)
18. GCC (16.2.0), with C and C++ compilers
19. GNU Make (4.4.1)

`var/chroot` is separate from the cross-compiler's sysroot. It is the start of Crusoe's chroot build environment, but it is not complete yet.

After the build, enter the chroot as root with:

```bash
sudo ./bootstrap/enter-chroot
```

The script mounts the host's `/dev`, `/proc`, and `/sys`, creates a temporary `/run`, bind-mounts `var/cache` at `/bootstrap/sources`, and bind-mounts `bootstrap/inchroot` at `/bootstrap/inchroot`. The source archives, patches, and in-chroot scripts are then available inside the chroot. These mounts are removed when the shell exits.

## Build files

- `var/cache` holds downloaded source archives and patches.
- `var/cross` holds the cross-compiler that runs on the build host, its host-side Zstandard dependency, and the Crusoe headers and libraries in the compiler's sysroot.
- `var/chroot` is the filesystem tree being prepared for the chroot environment.
- `var/work` holds source and build files while a step runs. Successful builds remove their work directory; failed builds keep it for inspection. Set `CRUSOE_WORK` to choose a work directory.

Each full run rebuilds `var/cross` and `var/chroot`.
