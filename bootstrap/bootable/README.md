# Build the foundation for Crusoe's first bootable system

Scripts in this directory run inside the builder chroot and build the
foundation for Crusoe's first x86_64 target system under `/mnt`. This stage
installs the kernel, 64-bit and 32-bit glibc, ncurses, Bash, Coreutils, and
GRUB for BIOS boot. With no init program installed, the kernel falls back to
`/bin/sh`, which is Bash. The target also needs Dinit and other services for a
normal boot.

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

The current test disk is `/dev/vdb`. It has an MBR partition table and one ext4 partition, `/dev/vdb1`, mounted at `/mnt` while installing the target. Fedora remains on its separate disk. The plan is to choose which disk to start from using the firmware boot menu or boot order.

GRUB 2.16 is selected for BIOS boot. Its MBR installation needs free embedding
space between the MBR and the first partition. Before installing GRUB to the
disk, verify that `/dev/vdb1` starts at least 2000 sectors from the start of
`/dev/vdb` (normally 2048 sectors on a 1 MiB-aligned disk).

## What the target system needs

Crusoe has selected **Dinit** as its init and service manager for the first bootable system and the planned RPM-based distribution. A separate logging service has not been selected yet.

### Tools for building software and RPMs

This is the planned target toolset. The current bootable stage installs the
kernel, both glibc ABIs, ncurses, Bash, Coreutils, and GRUB; later steps will
install the remaining build and system packages.

The target needs versions of these tools that run on Crusoe, so it can build software and RPM packages:

- **Compiler and linker:** GCC for C and C++, Binutils, and GNU Make
- **Basic commands:** Bash, Coreutils, Sed, Grep, Gawk, Findutils, and Diffutils
- **Working with source:** Patch, Tar, Gzip, XZ Utils, Zstandard, and PCRE2 for Grep's `-P` support
- **C library:** 64-bit and 32-bit glibc, their runtime libraries, and both
  dynamic loaders
- **Terminal support:** 64-bit and 32-bit ncurses libraries and the terminfo
  database used by terminal programs
- **Linux userspace headers:** exported from the kernel source with `headers_install`. These let programs and libraries use the Linux kernel interface. The bootable kernel step installs them alongside the kernel image and modules. The header install uses `rsync` from the builder chroot; the target does not need it for this step.
- **System inspection:** procps-ng

The builder already contains the compiler, libraries, and many common commands. It does not include procps-ng, which provides tools such as `ps`, `top`, and `free`. The target build scripts will install the Crusoe versions under `/mnt`.

### Booting and basic system services

- **Linux kernel:** x86_64 support, the target disk and ext4 filesystem drivers, Ethernet support, IPv4, IPv6, and any required modules
- **Firmware:** files needed by the selected hardware, including some Ethernet adapters
- **Init and service management:** Dinit
- **kmod:** loading kernel modules
- **e2fsprogs:** tools for checking and maintaining the ext4 filesystem
- **util-linux:** tools such as `mount`, `blkid`, and `agetty`
- **Bootloader:** GRUB 2.16 for BIOS and MBR, installed to the test disk by the bootable stage
- **Shadow:** local user and password management
- **Time zone data and CA certificates**

The first bootable system is intended to start without an initramfs: the kernel will include the storage and ext4 drivers it needs to mount the root filesystem directly. An initramfs can be added later if the boot setup needs early userspace, for example for encrypted root, LVM, RAID, or drivers loaded as modules.

## Multilib ABI layout

The target supports the x86_64 ABI and the 32-bit x86 ABI. The 32-bit loader
is available at `/lib/ld-linux.so.2`, with its libraries under `/usr/lib`.
The 64-bit loader is `/lib64/ld-linux-x86-64.so.2`, with its libraries under
`/usr/lib64`. The merged-`/usr` links in the target skeleton provide both
loader paths. The kernel configuration enables `CONFIG_IA32_EMULATION` so the
kernel can run 32-bit programs. The x32 ABI is not enabled.

The initial system programs, including Bash, are 64-bit. This foundation also
installs 32-bit glibc and ncurses. Other 32-bit programs need matching 32-bit
copies of any additional shared libraries they use. The target's multilib GCC,
Binutils, and compiler runtimes will be added in later target steps, before it
is used as a complete 32-bit RPM build environment.

### Ethernet and SSH access

For wired networking and remote access:

- Include the Ethernet driver in the kernel or install it as a module, with any required firmware.
- Use network configuration software that supports IPv4 DHCP and automatic IPv6 addressing through router advertisements (SLAAC, or Stateless Address Autoconfiguration). Enable DHCPv6 if the network requires it.
- Provide DNS resolution, either with a resolver service or by configuring `/etc/resolv.conf`. `iproute2` provides commands such as `ip`; `ethtool` is useful for diagnostics but is not required to bring up Ethernet.
- Build OpenSSH to provide its `sshd` server. To avoid reduced algorithm support,
  build it with `libcrypto` from a supported implementation;
  upstream currently lists OpenSSL, LibreSSL, AWS-LC, and BoringSSL. OpenSSH can
  build without `libcrypto`, but with fewer algorithms. Zlib adds optional SSH
  compression support.
- If password authentication will use Pluggable Authentication Modules (PAM), include Linux-PAM and libxcrypt and configure OpenSSH to use PAM.

Create an administrator account and install its public key. Generate SSH host keys for the target system, and configure the system to start networking and `sshd` at boot.

### RPM build environment

To build Crusoe RPMs, the target system also needs:

- RPM and `rpm-build`, which provides `rpmbuild`
- The compiler, linker, make program, C library, and basic commands listed above
- Common build tools as required by package recipes: M4, Autoconf, Automake, Libtool, Bison, Flex, pkgconf, Gettext, Perl, Python 3, CMake, Meson, Ninja, and Texinfo
- Source tools such as Git, curl, `file`, and Bzip2

The kernel build uses `bc` and the builder's elfutils `libelf` library for
`objtool`. The inchroot stage installs the full elfutils tools and libraries;
the target does not need them just to run the kernel. The kernel configuration
does not enable BPF Type Format (BTF) generation, so this build does not need
`pahole`. Module signing is disabled as well.

Kbuild still compiles `certs/extract-cert`, which links against the builder's
OpenSSL `libcrypto`; the inchroot stage supplies it. The installed kernel does
not need OpenSSL at runtime. The builder's kmod step provides `depmod`, which
`modules_install` uses to generate module dependency indexes under `/mnt`. The
target needs its own kmod installation to load modules at runtime.

Using `menuconfig` would require ncurses development files.

This is a starter toolset, not a complete dependency list for every Crusoe package. Each RPM spec file should list the tools and libraries it needs to build in its `BuildRequires` field.

DNF, createrepo_c, and GnuPG/RPM signing support will be useful when the first RPM repository is ready. They are not needed just to create RPM files.

## Building the target foundation

The in-chroot entry point `/bootstrap/build` runs builder rebuild steps before the target steps. To build only the target foundation, skipping the builder rebuild, pass `--bootable`:

```bash
/bootstrap/build --bootable
```

The builder must have the multilib GCC and glibc installed by the host-side
`./bootstrap/build`. That build creates both ABIs in the cross toolchain and
initial builder; an older single-ABI builder cannot be converted by
`--inchroot` alone. Once the builder has that baseline, run
`/bootstrap/build --inchroot` if its later-stage dependencies need rebuilding.
That stage builds OpenSSL and zlib, installs kmod with support for compressed
modules, and builds elfutils' `libelf` for the kernel's `objtool`. The initial
builder already has XZ and Zstandard, and Bzip2 lets `tar` unpack elfutils'
source archive. `modules_install` uses the builder's kmod `depmod` to create
module dependency indexes. Running `/bootstrap/build` with no options, or with
both `--inchroot` and `--bootable`, runs both stages.

The target steps first create its base directories under `/mnt`. The kernel
step exports userspace headers and builds the kernel from one source
extraction. The glibc and ncurses steps each build separate 64-bit and 32-bit
variants, installing 32-bit first and 64-bit second so shared headers and
utilities come from the native ABI while 32-bit-only libraries remain
installed. Ncurses also installs the terminfo database. Bash is built for
64-bit and installed as `/bin/sh`; its target `libtinfo` dependency is in
place before Bash is built. Coreutils is built natively for the target after
Bash; it provides `/usr/bin/false` for the non-login `bin` and `daemon`
accounts, as well as the `hostname` command. The GRUB step uses the target
filesystem UUID to find its boot files and the partition UUID as the kernel's
root-device argument. Its kernel command line includes
`nomodeset` so the current QEMU VirtIO GPU leaves the firmware text console
available during the shell-only boot. It prepares the BIOS GRUB files under
`/mnt/boot/grub` and installs GRUB's boot code to the whole disk containing the
partition mounted at `/mnt`.

The checked-in `kernel.config` starts from the kernel's x86_64 default and enables built-in virtio disk and network drivers, ext4, MBR partition support, IPv4, IPv6, automatic `/dev` population, and 32-bit x86 execution for the planned multilib system. The built-in root-storage and network drivers are available before any modules are loaded, without an initramfs. Userspace will still need to configure the network. The script installs the kernel image, modules, configuration, and `System.map` under `/mnt`.

The inchroot stage installs kmod in the builder, so `modules_install` runs
`depmod` and creates module dependency indexes under
`/mnt/lib/modules/<kernel-release>`. The target still needs its own kmod
installation to load modules at runtime.

The kernel step removes the `build` link created by `modules_install` because it points into the temporary kernel build tree, which the script deletes. Building external kernel modules will require a separate kernel development tree.

The GRUB menu entry includes the kernel release, for example,
`Crusoe Linux 7.3.10-crusoe`, and loads the matching image
`/boot/vmlinuz-7.3.10-crusoe`. The image name uses `CRUSOE_LINUX_VERSION` from
`bootstrap/versions` and `CONFIG_LOCALVERSION` from `kernel.config`; the GRUB
step checks that the matching image exists. It does not pass `init=`, so the
kernel uses its normal init fallback and tries `/bin/sh` if no init program is
installed. The bootable stage installs Bash and its runtime dependencies at
that path. The skeleton creates the `root`, `bin`, and `daemon` system accounts
and groups required by LSB 5.0, with password authentication locked for all
three. The target still needs Dinit and services for a normal boot.

The bootable GRUB step runs `grub-install` for the whole disk containing the
partition mounted at `/mnt`. It reports the detected disk, then writes GRUB's
BIOS boot code to that disk's MBR and embedding area on every run. For the
current layout, the target is `/dev/vdb1` on `/dev/vdb`. Before running the
stage, make sure `/mnt` is mounted from the Crusoe test partition; the script
prints the detected whole disk immediately before invoking `grub-install`.
GRUB recommends at least 1000 KiB between the MBR and the first partition for
BIOS embedding. See the
[GRUB BIOS installation guidance](https://www.gnu.org/software/grub/manual/grub/grub.html#BIOS-installation).

The target uses a merged-`/usr` layout. Its top-level paths point into `/usr`:

- `/bin` → `/usr/bin`; `/sbin` → `/usr/sbin`
- `/lib` → `/usr/lib`; `/lib64` → `/usr/lib64`

`/usr/bin` and `/usr/sbin` remain separate directories. `/usr/lib` and
`/usr/lib64` remain separate for 32-bit and 64-bit libraries, respectively.
`/usr` remains on the root filesystem.

The skeleton links `/var/run` to `/run` and `/var/lock` to `/run/lock`. The
current no-init target does not create `/run/lock`; early boot setup must
create it when Dinit is integrated, especially if `/run` is mounted as tmpfs.
The headers are installed under `/mnt/usr/include`. More target steps will be
added in dependency order.

The script sets `/root` to mode `0700` and `/tmp` and `/var/tmp` to `1777`. Package installation can create package-specific directories. The skeleton does not mount the target disk or virtual filesystems.

The remaining target setup includes `/etc/fstab`, a hostname and OS-release data, wired-network configuration, an administrator account, SSH configuration, and enabled boot, network, and SSH services. Later build steps will add the target's full multilib toolchain and the packages needed to build RPMs. The kernel stage installs the kernel under `/mnt/boot`; the GRUB stage installs its menu, BIOS files, and disk boot code.

## References

- [Linux userspace headers](https://docs.kernel.org/kbuild/headers_install.html)
- [Linux kernel build requirements](https://docs.kernel.org/process/changes.html)
- [OpenSSH server manual](https://man.openbsd.org/sshd.8)
- [Portable OpenSSH installation instructions](https://github.com/openssh/openssh-portable/blob/master/INSTALL)
- [RPM spec files and `BuildRequires`](https://rpm.org/docs/latest/manual/spec.html)
