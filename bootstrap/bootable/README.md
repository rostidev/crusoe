# Build Crusoe's first bootable system

Scripts in this directory run inside the builder chroot and install Crusoe's first bootable x86_64 system under `/mnt`. That target will later be used to build Crusoe's RPM packages. It is a starting system, not the complete distribution.

Prepare the builder with scripts in `bootstrap/inchroot/`. Those scripts rebuild and extend the builder filesystem. Scripts in this directory build the separate target under `/mnt`.

For host-side build and chroot-entry instructions, see [bootstrap/README.md](../README.md).

Build programs for their usual paths, such as `/usr` and `/etc`, then install them under the target root with `DESTDIR=/mnt` when the software supports it:

```bash
./configure --prefix=/usr
make
make DESTDIR=/mnt install
```

For example, that install step writes to `/mnt/usr`; after booting the target system, those files are at `/usr`. Do not set the program's prefix to `/mnt`.

## Current test disk

The current test disk is `/dev/vdb`. It has an MBR partition table and one ext4 partition, `/dev/vdb1`, with the MBR boot flag set. The partition is mounted at `/mnt` while installing the target. Fedora remains on its separate disk. The plan is to choose which disk to start from using the firmware boot menu or boot order.

The bootloader has not been selected yet. The partition layout can be revisited if the chosen bootloader needs a different arrangement.

## What the target system needs

Crusoe has selected **Dinit** as its init and service manager for the first bootable system and the planned RPM-based distribution. A separate logging service has not been selected yet.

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
- **Init and service management:** Dinit
- **kmod:** loading kernel modules
- **e2fsprogs:** tools for checking and maintaining the ext4 filesystem
- **util-linux:** tools such as `mount`, `blkid`, and `agetty`
- **Bootloader:** not selected yet; it must support the intended firmware mode and disk layout
- **Shadow:** local user and password management
- **Time zone data and CA certificates**

The first bootable system is intended to start without an initramfs: the kernel will include the storage and ext4 drivers it needs to mount the root filesystem directly. An initramfs can be added later if the boot setup needs early userspace, for example for encrypted root, LVM, RAID, or drivers loaded as modules.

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

The target steps first create its base directories under `/mnt`, then install Linux userspace headers from the cached kernel source archive. The target uses a merged-`/usr` layout. Its top-level paths point into `/usr`:

- `/bin` → `/usr/bin`; `/sbin` → `/usr/sbin`
- `/lib` → `/usr/lib`; `/lib64` → `/usr/lib64`

`/usr/bin` and `/usr/sbin` remain separate directories. `/usr/lib` and `/usr/lib64` also remain separate; Crusoe plans to use them for 32-bit and 64-bit libraries, respectively. The current bootstrap does not install 32-bit libraries yet. `/usr` remains on the root filesystem.

The skeleton also links `/var/run` and `/var/lock` to their runtime locations under `/run`. The headers are installed under `/mnt/usr/include`. More target steps will be added in dependency order.

The script sets `/root` to mode `0700` and `/tmp` and `/var/tmp` to `1777`. Package installation can create package-specific directories. The skeleton does not mount the target disk or virtual filesystems.

The target also needs `/etc/fstab`, a hostname and OS-release data, wired-network configuration, resolver setup, an administrator account, SSH configuration, and enabled boot, network, and SSH services. Install the kernel under `/mnt/boot`. Once a bootloader is selected, install and configure it for the target disk.

## References

- [Linux userspace headers](https://docs.kernel.org/kbuild/headers_install.html)
- [Linux kernel build requirements](https://docs.kernel.org/process/changes.html)
- [OpenSSH server manual](https://man.openbsd.org/sshd.8)
- [Portable OpenSSH installation instructions](https://github.com/openssh/openssh-portable/blob/master/INSTALL)
- [RPM spec files and `BuildRequires`](https://rpm.org/docs/latest/manual/spec.html)
