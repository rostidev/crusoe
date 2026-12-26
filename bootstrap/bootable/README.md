# Build the foundation for Crusoe's first bootable system

Scripts in this directory run inside the builder chroot and build the
foundation for Crusoe's first x86_64 target system under `/mnt`. Shared native
builds of OpenSSL, zlib, XZ, Zstandard, kmod, ncurses, Bash, and Coreutils are
installed into both the builder and target, so later build steps use the same
versions and build outputs. The stage builds and installs multilib glibc for
the target; the builder already has its native multilib glibc from the inchroot
stage. It also installs util-linux into the target, along with the kernel, an
initial CA bundle, and GRUB for BIOS boot. With no init program installed, the
kernel falls back to `/bin/sh`, which is Bash. The target also needs Dinit and
other services for a normal boot.

Prepare the builder with scripts in `bootstrap/inchroot/`. Those scripts
rebuild and extend the builder filesystem. Bootable scripts install target-only
components under `/mnt` and install selected shared builds into both roots.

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
kernel, both glibc ABIs, OpenSSL, zlib, XZ, Zstandard, and ncurses for both
ABIs, Bash, Coreutils, the available util-linux utilities and libraries, kmod,
an initial CA bundle, and GRUB; later steps will install the remaining build
and system packages.

The target needs versions of these tools that run on Crusoe, so it can build software and RPM packages:

- **Compiler and linker:** GCC for C and C++, Binutils, and GNU Make
- **Basic commands:** Bash, Coreutils, Sed, Grep, Gawk, Findutils, and Diffutils
- **Working with source:** Patch, Tar, Gzip, XZ Utils, Zstandard, zlib, and PCRE2 for Grep's `-P` support
- **C library:** 64-bit and 32-bit glibc, their runtime libraries, and both
  dynamic loaders
- **Cryptography:** 64-bit and 32-bit OpenSSL runtime libraries, native 64-bit
  development headers, and the `openssl` command
- **Terminal support:** 64-bit and 32-bit ncurses libraries and the terminfo
  database used by terminal programs
- **Linux userspace headers:** exported from the kernel source with `headers_install`. These let programs and libraries use the Linux kernel interface. The inchroot headers step installs them in the builder; the bootable kernel step exports the same pinned headers to the target. Both use `ARCH=x86_64`. Header installation uses the builder's `rsync`; the target does not need `rsync` for this step.
- **System inspection:** procps-ng

The builder already contains the compiler, libraries, and many common
commands. It does not include procps-ng, which provides tools such as `ps`,
`top`, and `free`. Target-only tools are installed under `/mnt`; selected
shared builds also update the builder from the same build output.

### Booting and basic system services

- **Linux kernel:** x86_64 support, the target disk and ext4 filesystem drivers, Ethernet support, IPv4, IPv6, and any required modules
- **Firmware:** files needed by the selected hardware, including some Ethernet adapters
- **Init and service management:** Dinit
- **kmod:** loading kernel modules
- **e2fsprogs:** tools for checking and maintaining the ext4 filesystem
- **util-linux:** tools such as `dmesg`, `mount`, `blkid`, `lsblk`, `findmnt`,
  and `agetty`. The bootable build requests the upstream program set. It
  includes util-linux's `kill`; the pinned Coreutils build does not install
  that command by default. NLS, Python bindings, and systemd integration are
  disabled; programs whose optional dependencies are absent are not built.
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
installs 32-bit runtime libraries for glibc, ncurses, OpenSSL, zlib, XZ
(`liblzma`), and Zstandard (`libzstd`). OpenSSL's generated public
configuration header is ABI-specific, so this stage keeps the native 64-bit
development headers and command; 32-bit OpenSSL development headers need an
architecture-specific layout in a later step. Other 32-bit programs need
matching 32-bit copies of any additional shared libraries they use. The
util-linux command suite and libraries are currently built for the native
64-bit ABI. The target's multilib GCC, Binutils, and compiler runtimes will be
added in later target steps, before it is used as a complete 32-bit RPM build
environment.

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

Kbuild compiles `certs/extract-cert`, which links against the builder's
OpenSSL `libcrypto`. The bootable OpenSSL step runs before the kernel build and
installs the same OpenSSL build into the builder and target. The inchroot
OpenSSL build remains necessary for Python earlier in the build. The installed
kernel does not need OpenSSL at runtime. Before the kernel build, the bootable
stage builds multilib zlib, XZ, and Zstandard and installs those same builds
into the builder and target. It then builds kmod with support for all three
compression formats and installs that build into both roots. The builder's
`depmod` is used by `modules_install` to generate module dependency indexes
under `/mnt`; the target gets the matching module tools, including `modprobe`.

Using `menuconfig` would require ncurses development files.

This is a starter toolset, not a complete dependency list for every Crusoe package. Each RPM spec file should list the tools and libraries it needs to build in its `BuildRequires` field.

DNF, createrepo_c, and GnuPG/RPM signing support will be useful when the first RPM repository is ready. They are not needed just to create RPM files.

## Building the target foundation

The in-chroot entry point `/bootstrap/build` runs the inchroot stage before
the bootable stage by default. Pass `--bootable` to skip the inchroot stage
and run the bootable steps directly:

```bash
/bootstrap/build --bootable
```

Some bootable steps install the same shared builds into both the builder and
the target, so `--bootable` also updates selected tools in the builder.

The builder must have the multilib GCC and glibc installed by the host-side
`./bootstrap/build`. That build creates both ABIs in the cross toolchain and
initial builder; an older single-ABI builder cannot be converted by
`--inchroot` alone. When the pinned kernel version changes, rerun the complete
bootstrap rather than only `--bootable`, so the builder headers and target
headers are both refreshed from that version. Once the builder has that
baseline, run
`/bootstrap/build --inchroot` if its later-stage dependencies need rebuilding.
That stage builds OpenSSL and zlib and builds elfutils' `libelf` for the
kernel's `objtool`. Bzip2 lets `tar` unpack elfutils' source archive. The
bootable stage rebuilds zlib and builds XZ and Zstandard for both ABIs, then
installs those same builds into the builder and target before building kmod.
The resulting compression-enabled kmod is installed in both roots before the
kernel step, so `modules_install` can use the builder's `depmod` to create
module dependency indexes. Running `/bootstrap/build` with no options, or with
both `--inchroot` and `--bootable`, runs both stages.

The target steps first create its base directories under `/mnt`. OpenSSL then
builds both ABIs before the kernel step; it installs only the 32-bit runtime
libraries before the full 64-bit installation in each root. OpenSSL generates
an architecture-specific public configuration header, so the shared
development headers and `openssl` command come from the native 64-bit build;
the 32-bit shared libraries remain available to 32-bit applications. Its
build uses the builder's Perl `Text::Template` module, which the inchroot
stage installs and version-checks. The CA bundle step then copies the builder's
`/etc/ssl/cert.pem` into the target. The zlib, XZ, and Zstandard steps build
separate 32-bit and 64-bit variants and install the same outputs into both
roots. The kmod step follows those libraries and installs its
compression-enabled build into both roots. The kernel step then exports the
same userspace headers already installed in the builder to the target and
builds the kernel from one source extraction. The glibc step builds separate
64-bit and 32-bit variants against the target headers and installs them only
in the target; the builder keeps the native multilib glibc from the inchroot
stage. The ncurses step builds both variants and installs 32-bit first and
64-bit second in each root so shared files come from the native ABI while
32-bit-only libraries remain installed.

`enter-chroot` refreshes the builder CA bundle from the host trust bundle on
entry, so this is initial bootstrap trust data; a Crusoe-managed CA
certificates package should replace it later.

Ncurses also installs the terminfo database. The earlier kmod step installs
module tools in both roots with support for compressed modules. OpenSSL,
zlib, XZ, Zstandard, kmod, and ncurses run `ldconfig` in both roots to refresh
their library caches. Bash is built for 64-bit after ncurses and installed as
`/bin/sh` in both roots. Coreutils is built natively after Bash with OpenSSL
support enabled, so its checksum commands use the same 64-bit `libcrypto`
build installed in both roots.
Coreutils also provides `/usr/bin/false` for the non-login `bin` and `daemon`
accounts, as well as the `hostname` command. The GRUB build installs its
utilities and BIOS platform files into both roots. The generated target
`grub.cfg` uses the target filesystem UUID to find its boot files and the
partition UUID as the kernel's root-device argument. The menu stays in text
mode. When starting Linux, GRUB loads its video modules and sets
`gfxpayload=auto` to pass a BIOS VBE framebuffer mode to the kernel. The
kernel command line also uses `rootwait rw console=tty0 quiet`.

The checked-in `kernel.config` starts from the kernel's x86_64 default and
enables built-in virtio disk and network drivers, ext4, MBR partition support,
IPv4, IPv6, automatic `/dev` population, and 32-bit x86 execution for the
planned multilib system. It also enables the framebuffer console and VESA DRM
driver for the VBE mode passed by GRUB. DRM panic is configured to show recent
kernel log messages after a panic. The `quiet` argument suppresses most
routine console messages; the kernel log remains available through `dmesg`.
The built-in root-storage and network drivers are available before any
modules are loaded, without an initramfs. Userspace will still need to
configure the network. The script installs the kernel image, modules,
configuration, and `System.map` under `/mnt`.

The bootable kmod step installs compression-enabled kmod into the builder
before the kernel build and into the target for runtime module management.
`modules_install` runs the builder's `depmod` and creates module dependency
indexes under `/mnt/lib/modules/<kernel-release>`. This step currently uses
kmod's Autotools build. Upstream plans to remove Autotools in v35, so switch
this step to Meson before moving past the v34 series
([upstream README](https://kernel.googlesource.com/pub/scm/utils/kernel/kmod/kmod/%2B/refs/heads/kmod-34.y)).

The kernel step removes the `build` link created by `modules_install` because it points into the temporary kernel build tree, which the script deletes. Building external kernel modules will require a separate kernel development tree.

The GRUB menu title uses the upstream version from `bootstrap/versions`, for
example `Crusoe Linux 7.3.11`. The kernel image path includes Crusoe's fixed
`-crusoe` localversion, `/boot/vmlinuz-7.3.11-crusoe`; the GRUB step checks
that the matching image exists. It does not pass `init=`, so the
kernel uses its normal init fallback and tries `/bin/sh` if no init program is
installed. The bootable stage installs Bash and its runtime dependencies at
that path. The skeleton creates the `root`, `bin`, and `daemon` system accounts
and groups required by LSB 5.0, with password authentication locked for all
three. It creates the conventional `tty` group (GID 5), which util-linux's
`wall` uses, in both the builder and target. The target still needs Dinit and
services for a normal boot.

The bootable GRUB step installs the same build's native utilities and BIOS
platform files into the builder and target. It then runs the builder's
`grub-install` for the whole disk containing the partition mounted at `/mnt`.
The command writes GRUB's BIOS boot code to that disk's MBR and embedding area
on every run. For the current layout, the target is `/dev/vdb1` on `/dev/vdb`.
Before running the stage, make sure `/mnt` is mounted from the Crusoe test
partition; the script prints the detected whole disk immediately before
invoking `grub-install`.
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
