# Crusoe bootstrap

The bootstrap scripts build a cross-compiler and the first Crusoe userspace tools. They prepare the chroot used to build Crusoe's first bootable system. The chroot is a build environment, not a bootable system.

## Build the bootstrap environment

Run the build from the project directory on an x86_64 Linux host:

```bash
./bootstrap/build
```

The build has two stages:

1. **`prechroot/`** builds host-side tools and the Crusoe cross-compiler: Zstandard, Binutils, GCC, Linux userspace headers, and glibc.
2. **`chroot/`** uses that compiler to install a small set of Crusoe tools and libraries into `var/chroot`.

The current chroot set includes Linux userspace headers, glibc, Bash, Coreutils, Sed, PCRE2, Grep, Gawk, Findutils, Diffutils, Patch, Gzip, XZ Utils, Zstandard, Tar, Binutils, GCC, GNU Make, and Rsync. Rsync is needed by the kernel's `headers_install` target when building the first target system. The exact versions and build options are listed in the scripts under `bootstrap/chroot/`.

`var/chroot` is separate from the cross-compiler's sysroot. It contains the tools needed to continue building from inside the chroot, but is not yet a complete system.

Each full build recreates `var/cross` and `var/chroot`. Exit `enter-chroot` before starting another build so its mounts are cleaned up first.

## Enter the chroot

Pass the target root partition to `enter-chroot`. For the current test disk:

```bash
sudo ./bootstrap/enter-chroot /dev/vdb2
```

To create a fresh ext4 filesystem labeled `CRUSOE_ROOT` before entering, add `--format`:

```bash
sudo ./bootstrap/enter-chroot --format /dev/vdb2
```

This erases the existing contents of that partition. The option accepts a partition, not a whole disk. Without `--format`, the script mounts the existing filesystem without changing it.

The script mounts the target root at `/mnt` inside the chroot. It also makes the host's `/dev`, `/proc`, and `/sys` available, creates a temporary `/run`, and mounts the source cache, `bootstrap/versions`, and `bootstrap/inchroot` scripts at `/bootstrap/sources`, `/bootstrap/versions`, and `/bootstrap/inchroot`. These mounts are removed when you exit the chroot.

The current test layout uses ext4 for the root partition. The separate BIOS boot partition is not mounted; GRUB will use it when installed to the target disk.

## Build files

- `var/cache` stores downloaded source archives and patches.
- `var/cross` stores the host-side cross-compiler and its Crusoe sysroot.
- `var/chroot` is the filesystem tree used as the build chroot.
- `var/work` holds source and build files while a step runs. Successful steps remove their work directory; failed steps leave it for inspection. Set `CRUSOE_WORK` to choose a work directory.
