# Build Crusoe's first bootable system

Scripts in this directory run inside the builder chroot and install Crusoe's first bootable x86_64 system under `/mnt`. That target will later be used to build Crusoe's RPM packages. It is a starting system, not the complete distribution.

Prepare the builder with scripts in `bootstrap/inchroot/`. Those scripts rebuild and extend the builder under its own `/usr`. Scripts in this directory build the separate target under `/mnt`.

## Enter the build chroot

From the project directory, pass the target root partition to `enter-chroot`. `/dev/vdb2` is the current test partition; replace it with the partition you intend to use if different:

```bash
sudo ./bootstrap/enter-chroot /dev/vdb2
```

To format the root partition as ext4 with label `CRUSOE_ROOT` before mounting it, run `sudo ./bootstrap/enter-chroot --format /dev/vdb2` instead. This erases the partition's existing contents; without `--format`, the existing filesystem is mounted as-is.

The script mounts the partition at `/mnt`. It also makes the cached sources available at `/bootstrap/sources`, the version list at `/bootstrap/versions`, builder scripts at `/bootstrap/inchroot`, and target scripts at `/bootstrap/bootable`. These mounts are removed when you exit the chroot.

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

**Crusoe's init system is undecided.** systemd, Dinit, and other maintained options remain under consideration. The choice will affect how boot tasks and services are defined and started.

### Tools for building software and RPMs

The target needs versions of these tools that run on Crusoe, so it can build software and RPM packages:

- **Compiler and linker:** GCC for C and C++, Binutils, and GNU Make
- **Basic commands:** Bash, Coreutils, Sed, Grep, Gawk, Findutils, and Diffutils
- **Working with source:** Patch, Tar, Gzip, XZ Utils, Zstandard, and PCRE2 for Grep's `-P` support
- **C library:** glibc and its runtime libraries
- **Linux userspace headers:** exported from the kernel source with `headers_install`. These let programs and libraries use the Linux kernel interface. They are installed separately from the kernel image and modules. The install command uses `rsync` from the builder chroot; the target does not need it for this step.
- **System inspection:** procps-ng

The builder already contains the compiler, libraries, and many common commands. It does not include procps-ng, which provides tools such as `ps`, `top`, and `free`. The target build scripts will install the Crusoe versions under `/mnt`.

### Booting and basic system services

- **Linux kernel:** x86_64 support, the target disk and ext4 filesystem drivers, Ethernet support, IPv4, IPv6, and any required modules
- **Firmware:** files needed by the selected hardware, including some Ethernet adapters
- **Init and service management:** undecided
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
- Use network configuration software that supports IPv4 DHCP and automatic IPv6 addressing through router advertisements (SLAAC, or Stateless Address Autoconfiguration). Enable DHCPv6 if the network requires it.
- Provide DNS resolution, either with a resolver service or by configuring `/etc/resolv.conf`. `iproute2` provides commands such as `ip`; `ethtool` is useful for diagnostics but is not required to bring up Ethernet.
- Build OpenSSH to provide its `sshd` server. It requires `libcrypto` from a supported implementation; upstream currently lists OpenSSL, LibreSSL, AWS-LC, and BoringSSL. Zlib adds optional SSH compression support.
- If password authentication will use Pluggable Authentication Modules (PAM), include Linux-PAM and libxcrypt and configure OpenSSH to use PAM.

Create an administrator account and install its public key. Generate SSH host keys for the target system, and configure the system to start networking and `sshd` at boot.

### RPM build environment

To build Crusoe RPMs, the target system also needs:

- RPM and `rpm-build`, which provides `rpmbuild`
- The compiler, linker, make program, C library, and basic commands listed above
- Common build tools as required by package recipes: M4, Autoconf, Automake, Libtool, Bison, Flex, pkgconf, Gettext, Perl, Python 3, CMake, Meson, Ninja, and Texinfo
- Source tools such as Git, curl, `file`, and Bzip2

Building the kernel also requires `bc`. Some kernel options need `pahole` to generate BPF Type Format (BTF) data, OpenSSL and libelf development files, or ncurses development files for `menuconfig`.

This is a starter toolset, not a complete dependency list for every Crusoe package. Each RPM spec file should list the tools and libraries it needs to build in its `BuildRequires` field.

DNF, createrepo_c, and GnuPG/RPM signing support will be useful when the first RPM repository is ready. They are not needed just to create RPM files.

## Installing the target system

The in-chroot entry point `/bootstrap/build` runs builder rebuild steps before the target steps. To build only the target, skipping the builder rebuild, pass `--bootable`:

```bash
/bootstrap/build --bootable
```

Pass `--inchroot` to run only the builder rebuild steps. Running `/bootstrap/build` with no options, or with both `--inchroot` and `--bootable`, runs both stages.

The target steps first create its base directories under `/mnt`, then install Linux userspace headers from the cached kernel source archive. The target keeps separate `/bin` and `/usr/bin`, `/sbin` and `/usr/sbin`, and `/lib` and `/usr/lib` directories, plus separate `/lib64` and `/usr/lib64` directories. It also links `/var/run` and `/var/lock` to their runtime locations under `/run`. The headers are installed under `/mnt/usr/include`. More target steps will be added in dependency order.

The script sets `/root` to mode `0700` and `/tmp` and `/var/tmp` to `1777`. Package installation can create package-specific directories. The skeleton does not mount the target disk or virtual filesystems.

The target also needs `/etc/fstab`, a hostname and OS-release data, wired-network configuration, resolver setup, an administrator account, SSH configuration, and enabled boot, network, and SSH services. Install the kernel under `/mnt/boot`, then install GRUB's BIOS boot code to `/dev/vdb` with its files under the target's `/boot`.

## References

- [Linux userspace headers](https://docs.kernel.org/kbuild/headers_install.html)
- [Linux kernel build requirements](https://docs.kernel.org/process/changes.html)
- [systemd-networkd configuration (example)](https://www.freedesktop.org/software/systemd/man/latest/systemd.network.html)
- [OpenSSH server manual](https://man.openbsd.org/sshd.8)
- [Portable OpenSSH installation instructions](https://github.com/openssh/openssh-portable/blob/master/INSTALL)
- [RPM spec files and `BuildRequires`](https://rpm.org/docs/latest/manual/spec.html)
