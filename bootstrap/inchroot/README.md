# Build Crusoe's first bootable system

Scripts in this directory run inside `var/chroot`. They will build Crusoe's first bootable x86_64 system on a separate target disk. That system will also be used to build the regular Crusoe RPM packages.

This is a bootstrap system, not the complete Crusoe distribution.

## Enter the build chroot

From the project directory, pass the target root partition to `enter-chroot`:

```bash
sudo ./bootstrap/enter-chroot /dev/vdb2
```

To format the root partition as ext4 with label `CRUSOE_ROOT` before mounting it, run `sudo ./bootstrap/enter-chroot --format /dev/vdb2` instead. This erases the partition's existing contents; without `--format`, the existing filesystem is mounted as-is.

The script mounts that partition at `/mnt` inside the chroot. It also makes the source cache available at `/bootstrap/sources`, the version manifest at `/bootstrap/versions`, and these scripts at `/bootstrap/inchroot`. The mounts are removed when you exit the shell.

Build programs for their usual paths, such as `/usr` and `/etc`, then install them under the target root with `DESTDIR=/mnt` when the software supports it:

```bash
./configure --prefix=/usr
make
make DESTDIR=/mnt install
```

For example, that install step writes to `/mnt/usr`; after booting the target system, those files are at `/usr`. Do not set the program's prefix to `/mnt`.

## Current target disk plan

The current test disk is `/dev/vdb`, with a GPT partition table:

| Partition | Purpose | Filesystem |
| --- | --- | --- |
| `/dev/vdb1` | BIOS boot partition for GRUB | None; leave it unformatted |
| `/dev/vdb2` | Crusoe root filesystem, mounted at `/mnt` while installing | ext4, label `CRUSOE_ROOT` |

The plan is to boot in legacy BIOS mode and select the Fedora or Crusoe disk in the firmware boot menu or boot order. GRUB will be installed for BIOS to the whole Crusoe disk (`/dev/vdb`); its BIOS boot partition is not mounted. The Fedora system remains on its separate disk.

## What the target system needs

### Build tools and basic commands

The target needs native versions of these tools so it can build software and RPM packages:

- **Compiler and linker:** GCC for C and C++, Binutils, and GNU Make
- **Basic commands:** Bash, Coreutils, Sed, Grep, Gawk, Findutils, and Diffutils
- **Working with source:** Patch, Tar, Gzip, XZ Utils, Zstandard, and PCRE2 for Grep's `-P` support
- **C library:** glibc and its runtime libraries
- **Linux userspace headers:** exported from the kernel source with `headers_install`; these are used to build userspace programs and are installed separately from the kernel image and modules. The kernel's install target uses Rsync from the builder chroot; Rsync is not installed on the target system.
- **System inspection:** procps-ng

Most of the compiler, libraries, and commands are already available in `var/chroot` as bootstrap tools. The current chroot build does not include procps-ng. The in-chroot scripts will build native copies and install them on the target disk.

### Booting and basic system services

- **Linux kernel:** x86_64 support, the target disk and ext4 filesystem drivers, Ethernet support, IPv4, IPv6, and any required modules
- **Firmware:** files needed by the selected hardware, including some Ethernet adapters
- **systemd:** system startup, device management, and logs; enable `systemd-networkd` and `systemd-resolved`
- **kmod:** loading kernel modules
- **e2fsprogs:** tools for checking and maintaining the ext4 filesystem
- **util-linux:** tools such as `mount`, `blkid`, and `agetty`
- **GRUB:** BIOS bootloader installed to the target disk
- **Shadow:** local user and password management
- **Time zone data and CA certificates**

Dracut can create an initramfs if the root disk needs drivers or other setup before it can be mounted. It may be unnecessary if the kernel includes all required drivers and can mount the root filesystem directly.

### Ethernet and SSH access

For wired networking and remote access:

- Include the Ethernet driver in the kernel or install it as a module, with any required firmware.
- Use `systemd-networkd` for IPv4 DHCP and IPv6 router advertisements/SLAAC. Enable DHCPv6 if the network requires it.
- Use `systemd-resolved` for DNS and `iproute2` for commands such as `ip`. `ethtool` is useful for diagnostics but is not required to bring up Ethernet.
- Build OpenSSH with its `sshd` server. OpenSSL/libcrypto is required; zlib is optional for SSH compression.
- If password authentication will use PAM, include Linux-PAM and libxcrypt and configure OpenSSH to use PAM.

Create an administrator account and install its public key. Generate SSH host keys for the target system, and enable the network and SSH services.

### RPM build environment

To build Crusoe RPMs, the target system also needs:

- RPM and `rpm-build`, which provides `rpmbuild`
- The compiler, linker, make program, C library, and basic commands listed above
- Common build tools as required by package recipes: M4, Autoconf, Automake, Libtool, Bison, Flex, pkgconf, Gettext, Perl, Python 3, CMake, Meson, Ninja, and Texinfo
- Source tools such as Git, curl, `file`, and Bzip2

Building the kernel also requires `bc`. Depending on kernel options, it may require pahole for BTF, OpenSSL and libelf development files, or ncurses development files for `menuconfig`.

This is a starter toolset, not a complete dependency list for every Crusoe package. Each RPM spec file should list its actual build dependencies in `BuildRequires` as the package set and build options are defined.

DNF, createrepo_c, and GnuPG/RPM signing support will be useful when the first RPM repository is ready. They are not needed just to create RPM files.

## Installing the target system

Run the in-chroot build script from the entered chroot:

```bash
/bootstrap/inchroot/build
```

The build script runs the target skeleton first, then installs Linux userspace headers from the cached kernel source archive. The skeleton creates the target's base directories and mount points under `/mnt`. This is separate from `bootstrap/chroot/skeleton`, which creates the builder chroot at `var/chroot`. It uses a classic split layout: `/bin` and `/usr/bin`, `/sbin` and `/usr/sbin`, and `/lib` and `/usr/lib` are separate directories; `/lib64` and `/usr/lib64` are separate as well. It also provides the `/var/run` and `/var/lock` compatibility links used with `/run`. The headers are installed under `/mnt/usr/include`. Future in-chroot install scripts will be added to `build` in dependency order.

The script sets `/root` to mode `0700` and `/tmp` and `/var/tmp` to `1777`. Package installation can create package-specific directories. The skeleton does not mount the target disk or virtual filesystems.

The target also needs `/etc/fstab`, a hostname and OS-release data, wired-network configuration, resolver setup, an administrator account, SSH configuration, and enabled boot, network, and SSH services. Install the kernel under `/mnt/boot`, then install GRUB's BIOS boot code to `/dev/vdb` with its files under the target's `/boot`.

## References

- [Linux userspace headers](https://docs.kernel.org/kbuild/headers_install.html)
- [Linux kernel build requirements](https://docs.kernel.org/process/changes.html)
- [systemd network configuration](https://www.freedesktop.org/software/systemd/man/latest/systemd.network.html)
- [OpenSSH server manual](https://man.openbsd.org/sshd.8)
- [RPM spec files and `BuildRequires`](https://rpm.org/docs/latest/manual/spec.html)
