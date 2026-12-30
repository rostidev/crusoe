# Crusoe bootstrap

The bootstrap creates a native builder environment and uses it to assemble
Crusoe's first bootable target system. The builder lives in `var/chroot`; the
cross-toolchain and its sysroot live in `var/cross`. During an in-chroot build,
the target root filesystem is mounted at `/mnt`.

The bootstrap has four stages:

| Stage | Runs on | Purpose |
| --- | --- | --- |
| `prechroot` | Fedora host | Build the cross-toolchain and its Crusoe sysroot for 64-bit and 32-bit x86. |
| `chroot` | Fedora host | Use the cross-toolchain to create the initial builder filesystem. |
| `inchroot` | Builder chroot | Rebuild the builder's native libraries and prepare its build tools. |
| `bootable` | Builder chroot | Build the target and install selected shared builds, including GCC and libcap, into both roots. |

Package versions and source archive checksums are recorded in
[`versions`](versions). The build scripts in each stage define the actual
configuration and installation steps.

## Contents

- [Build the initial builder on Fedora](#build-the-initial-builder-on-fedora)
- [Enter the builder chroot](#enter-the-builder-chroot)
- [Build inside the chroot](#build-inside-the-chroot)
- [Multilib and filesystem layout](#multilib-and-filesystem-layout)
- [Inchroot stage](#inchroot-stage-rebuild-the-builder)
- [Bootable stage](#bootable-stage-build-the-first-target-system)
- [First boot and current disk setup](#first-boot-and-current-disk-setup)
- [Planned target system](#planned-target-system)
- [Build files and environment](#build-files-and-environment)

## Build the initial builder on Fedora

Run this on the project's x86_64 Fedora build host. The build script rejects
hosts that are not x86_64:

```bash
./bootstrap/build
```

This command removes and recreates `var/cross` and `var/chroot`. It preserves
the downloaded source cache in `var/cache`. The prechroot stage builds Zstandard,
Binutils, GCC Pass 1, the Linux userspace headers, both glibc ABIs, and the
complete cross GCC. The chroot stage then creates the builder and installs its
initial shell, libraries, build tools, and network-capable curl.

The wolfSSL source archive lacks a generated `configure` script, so its
`autogen.sh` needs Autoconf, Automake, and Libtool. The host-side kernel-header
exports use `rsync`. Install these additional Fedora packages:

```bash
sudo dnf install autoconf automake libtool rsync
```

The initial builder contains 64-bit and 32-bit glibc and a multilib GCC. Most
builder programs are 64-bit; the 32-bit libraries let its compiler link
32-bit x86 programs. Curl uses wolfSSL for HTTPS. The prechroot and chroot
header-export steps run on Fedora and use the host's `rsync`; later in-chroot
header exports use the builder's `rsync`, installed by the chroot stage.
The builder skeleton creates `/root` with mode `0700` and `/tmp` with mode
`1777`. The builder also has Readline settings for Bash: Delete removes the
character under the cursor, and Up and Down search command history.

The build creates a fresh `var/work/run-N` directory and removes it after a
successful full build. If a step fails, that work directory remains for
inspection. A host-side step run directly uses `var/work` by default.

## Enter the builder chroot

The current test root partition is `/dev/vdb1`. Pass the target root
partition explicitly:

```bash
sudo ./bootstrap/enter-chroot /dev/vdb1
```

To erase the partition and create a fresh ext4 filesystem labeled
`CRUSOE_ROOT`, add `--format`:

```bash
sudo ./bootstrap/enter-chroot --format /dev/vdb1
```

`--format` is destructive. Without it, the existing filesystem is mounted as
it is. `enter-chroot` requires root privileges, mounts the target partition at
`var/chroot/mnt`, enters the builder, and unmounts its temporary mounts on
exit.

Inside the chroot, `/` is the builder and `/mnt` is the target root. The
script also provides these paths:

| Path inside the chroot | What it provides | Setup |
| --- | --- | --- |
| `/dev`, `/proc`, `/sys` | Host device and kernel interfaces | Mounted by `enter-chroot` |
| `/run` | Runtime files for the chroot session | Mounted as tmpfs |
| `/bootstrap/build` | In-chroot build entry point | Copied from `bootstrap/build-inchroot` on entry |
| `/bootstrap/fetch` | Shared download and checksum helper | Copied on entry |
| `/bootstrap/sources` | Cached source archives and fetched upstream patches | Bind mount of `var/cache` |
| `/bootstrap/versions` | Pinned versions and checksums | Bind mount of `bootstrap/versions` |
| `/bootstrap/inchroot` | Builder rebuild scripts | Bind mount of `bootstrap/inchroot` |
| `/bootstrap/bootable` | Target build scripts | Bind mount of `bootstrap/bootable` |
| `/mnt` | Target root filesystem | Mount of the selected partition |

On entry, the script copies the host's resolver configuration to the builder's
`/etc/resolv.conf` and a host CA bundle to `/etc/ssl/cert.pem`. Curl uses these
files for DNS resolution and HTTPS certificate verification. The copied files
and the entry-point scripts remain in the builder after exit and are refreshed
the next time you enter. The mounted paths are unmounted on exit.

## Build inside the chroot

With no options, the in-chroot entry point runs both stages in order:

```bash
/bootstrap/build
```

Choose one of these options to run only one stage:

- `/bootstrap/build --inchroot` rebuilds or extends the builder.
- `/bootstrap/build --bootable` skips the inchroot stage and runs the target
  foundation steps.

Several bootable build scripts install the same build output into the builder
and target, so `--bootable` updates selected builder components too. `/mnt`
must be mounted from the intended target partition before running the bootable
stage; `enter-chroot` does this automatically.

An older single-ABI builder cannot gain the cross-toolchain and initial glibc
multilib layout by running `--inchroot`; recreate the host-side builder with
`./bootstrap/build` first.

## Multilib and filesystem layout

Crusoe builds the x86_64 ABI and the 32-bit x86 ABI. It does not build an x32
glibc. The cross GCC target is `x86_64-crusoe-linux-gnu`; GCC selects the
32-bit ABI with `-m32`. Some 32-bit configure steps, including glibc, use the
separate `i686-crusoe-linux-gnu` triplet as their host triplet.

The builder and target use a merged-`/usr` layout:

| ABI | Library directory | Dynamic loader |
| --- | --- | --- |
| 32-bit x86 | `/usr/lib` | `/lib/ld-linux.so.2` |
| x86_64 | `/usr/lib64` | `/lib64/ld-linux-x86-64.so.2` |

In both roots, `/bin`, `/sbin`, `/lib`, and `/lib64` are symlinks into their
matching `/usr` directories. The two library directories stay separate so
both ABIs can be installed together. The cross sysroot is created by the
toolchain and glibc build; it is not the builder or target skeleton, and its
layout is not established by these merged-`/usr` symlinks.

The build scripts use the same ABI layout for the builder and target. Kernel
headers are exported with `ARCH=x86_64` in the prechroot, chroot, inchroot,
and bootable stages.

## Inchroot stage: rebuild the builder

The inchroot scripts run natively inside the builder and install into `/`.
They execute in this order:

1. Install Linux userspace headers, then build zlib and ncurses.
2. Build Perl and Texinfo.
3. Rebuild Binutils, then build M4, Bison, Flex, bc, and pkgconf.
4. Build OpenSSL and bzip2.
5. Build Python and rebuild glibc for both ABIs.

The order supplies the tools and libraries needed by later steps. Ncurses
provides terminal handling and terminfo data for the builder. Texinfo provides
`makeinfo` for later Binutils, bc, glibc, and GCC builds. The pkgconf build
provides the `pkg-config` command name. OpenSSL is built after Perl; the script
installs the pinned Perl `Text::Template` module using Perl's module build
system before configuring OpenSSL. OpenSSL and bzip2 are available when
Python is built, enabling Python's `ssl` and `bz2` modules. Bzip2 also lets
`tar` unpack elfutils' `.tar.bz2` source archive.

Perl is built with thread support and a shared `libperl`. Python is built
shared, with test modules disabled and without bootstrapping pip during
installation. The inchroot and bootable bzip2 builds apply the same
[upstream fix](inchroot/patches/bzip2-CVE-2026-42250.patch) to an off-by-one
check in `bzip2recover` that could access its block arrays out of bounds.

WolfSSL remains the TLS library used by the builder's curl; OpenSSL is
installed alongside it under different library names.

The inchroot glibc build is native and multilib. The bootable stage builds GCC
after this glibc build and installs the same native compiler and runtimes into
both roots. The bootable elfutils build supplies `libelf`, which the kernel's
`objtool` host utility needs, and installs that build into both roots. The
builder's OpenSSL supplies `libcrypto` for Kbuild's `certs/extract-cert` host
utility. The bootable stage rebuilds OpenSSL and installs that same output in
both roots before building the kernel.

Perl, Texinfo, Python, OpenSSL, and bzip2 in this stage install in the builder.
Those installs do not populate `/mnt`; the bootable stage builds target
components separately or installs selected shared builds into both roots.

The builder's initial Bash comes from the chroot stage. The bootable stage
later builds Bash after ncurses and installs that build into both the builder
and target. Other shared dependencies are also built once and installed into
both roots.

## Bootable stage: build the first target system

The bootable scripts run inside the builder and install the initial target
under `/mnt`. Their current order is:

1. Create the target skeleton.
2. Build GCC, then OpenSSL and the target CA bundle.
3. Build zlib, XZ, Zstandard, and target bzip2, then build kmod with zlib, XZ,
   and Zstandard support.
4. Build elfutils, export kernel headers, then build the kernel and modules.
5. Build target glibc for both ABIs, then ncurses for both ABIs, Bash, and
   Coreutils.
6. Build Python, Meson, and Ninja, then util-linux, libcap, and Dinit. Build
   GRUB last and install its BIOS boot code on the disk containing the target
   partition mounted at `/mnt`.

GCC, OpenSSL, zlib, XZ, Zstandard, kmod, elfutils, ncurses, Bash, Coreutils,
Meson, Ninja, and libcap are each built once and installed into both the builder
and target. This makes the builder use the same build output as the target.
Bzip2 is built for both ABIs and installed into the target only; the inchroot
build remains the builder's 64-bit bzip2. Python is built for the target only;
the builder already has Python from the inchroot stage. The other target-only
installs are glibc, the kernel, the CA bundle, util-linux, and Dinit. Dinit's
initial service definitions are also installed only into the target. GRUB's
native utilities and BIOS files are installed into both roots; its
`grub-install` command runs in the builder and writes the target disk's boot
code.

Python is built with shared libpython, without test-only modules or pip
bootstrapping. The bootable dependency set does not build libffi or SQLite, so
Python lacks `_ctypes` and `_sqlite3`; package builds needing them must add
those dependencies and rebuild Python. Meson is assembled with upstream's
zipapp tool. Ninja is built with upstream's bootstrap script.

The GCC build applies
[`gcc-stage1-cxx17.patch`](bootable/patches/gcc-stage1-cxx17.patch). It changes
GCC's first bootstrap stage from C++14 to C++17 because the bundled ISL build
includes a C++17 test; it does not change the installed `g++` language mode.
The same native GCC build is installed into the builder and staged into the
target, including its compiler runtimes.

The OpenSSL build installs 32-bit runtime libraries and then the native
64-bit build's command, headers, and shared configuration files in each root.
OpenSSL's generated public configuration header is ABI-specific, so this
foundation provides 64-bit development headers and 32-bit runtime libraries;
32-bit OpenSSL development headers need a later architecture-specific layout.
The later 32-bit target programs will also need matching 32-bit copies of
any other shared libraries they use.

The zlib, XZ, Zstandard, bzip2, and ncurses builds produce 32-bit and 64-bit
libraries. Bzip2's 64-bit build supplies the final shared header and
command-line tools. The ncurses install keeps the shared headers and terminfo
data from the 64-bit build while retaining the 32-bit libraries. The ncurses
builds retain wide-character support and use `--with-termlib=tinfo`, which
provides the `libtinfo` name that Bash's configure script probes. Bash,
Coreutils, and util-linux are currently built for the native 64-bit ABI.
The bootable Coreutils build follows OpenSSL with support enabled, so it links
against the `libcrypto` build installed in both roots. Its configure step sets
`FORCE_UNSAFE_CONFIGURE=1` because Coreutils refuses to configure as root by
default and this in-chroot build runs as root.

The target's util-linux build requests the upstream all-programs set and
disables NLS, Python bindings, and systemd integration. The installed set
includes commands such as `dmesg`, `mount`, `blkid`, `lsblk`, `findmnt`,
`agetty`, `wall`, and `kill`.

The bootable stage builds libcap's native 64-bit library and development files
before Dinit. Dinit is compiled with support for shutdown, cgroups,
capabilities, I/O priority, OOM score adjustment, utmpx, and supplementary
group initialization. The target gets a `boot` service that starts the
console-shell service after early filesystem setup. That setup mounts `/proc`,
`/sys`, `/dev`, `/dev/pts`, `/dev/shm`, and `/run`, then creates `/run/lock`
and `/run/udev`. It skips filesystems that are already mounted, so an
initramfs can take over that early mount work later. Dinit's `starts-rwfs`
notification makes it reopen its control socket after `/run` is mounted. If
the root is later mounted read-only for a filesystem check, move that
notification to a dedicated root-remount service after the check and before
normal services start. The console-shell service restarts Bash if it exits,
leaving Dinit running as PID 1.

The bootable kmod build follows the compression libraries. Its `depmod` is
used by `modules_install` to create module dependency indexes under the
target's `/lib/modules/<kernel-release>`. The target also gets kmod tools such
as `modprobe`. Elfutils is built after the compression libraries and before
the kernel, providing the builder's `libelf` for `objtool`; the same native
64-bit elfutils output is installed into the target. The builder also supplies
`bc`, Flex, and Bison for the kernel build. Flex and Bison are available for
Kconfig tools, and `menuconfig` also needs ncurses development files. The
kernel configuration disables BTF generation and module signing, so this build
does not need `pahole` or signing keys. The target does not need elfutils just
to boot.

The kernel step exports headers from the pinned kernel source into
`/mnt/usr/include`, builds the kernel from that same source tree, and installs
the kernel image, modules, configuration, and `System.map` under `/mnt/boot`.
It removes the `build` symlink created by `modules_install` because the
temporary build tree is deleted when the script finishes. Building external
kernel modules will require a separate kernel development tree.

The kernel is built from the upstream x86_64 defconfig merged with
[`bootable/kernel.config`](bootable/kernel.config). The configuration enables
the target's virtio disk and network drivers, MBR partition support, ext4,
IPv4, IPv6, automatic `/dev` population, and 32-bit x86 execution. It also
enables framebuffer console support and VESA DRM. `CONFIG_DRM_PANIC_SCREEN`
is set to `kmsg`, so the DRM panic screen displays recent kernel log messages
after a panic. Kbuild receives the builder's OpenSSL and elfutils libraries
for host tools. The target kernel itself does not need OpenSSL at runtime.

## First boot and current disk setup

The current test setup uses `/dev/vdb1`, an ext4 partition on `/dev/vdb` with
an MBR partition table. The machine has been confirmed to boot in legacy BIOS
mode. The GRUB script detects the whole disk containing the partition mounted
at `/mnt`; it does not use a fixed disk name.

Before running it, confirm that `/mnt` is mounted from the intended target:
`grub-install` writes BIOS boot code to that disk's MBR and embedding area.

For BIOS installation to an MBR disk, GRUB recommends that the first
partition start at least 1000 KiB (2000 sectors) from the beginning of the
disk, leaving room for the embedded core image. Modern 1 MiB-aligned layouts
usually start the first partition at 2048 sectors. GRUB checks whether there
is enough embedding space during installation and reports if it is
insufficient. See the
[GRUB BIOS installation guidance](https://www.gnu.org/software/grub/manual/grub/grub.html#BIOS-installation).

The generated GRUB menu stays in text mode. Before starting Linux, it loads
video modules and sets `gfxpayload=auto` so GRUB passes a BIOS VBE framebuffer
mode to the kernel. It finds the target's boot files by filesystem UUID and
passes the partition UUID to Linux as `root=PARTUUID=...`. The kernel command
line includes `rootwait rw console=tty0 quiet`.

The GRUB menu title uses the pinned Linux version. The kernel image name adds
Crusoe's fixed `-crusoe` localversion. The default entry passes
`init=/usr/bin/dinit`, so Dinit runs as PID 1 and starts the configured console
shell. A second entry passes `init=/bin/sh` to retain a direct shell recovery
path. Both entries also have serial-console variants that pass
`console=ttyS0,115200n8` instead of `console=tty0`, allowing boot and shell
interaction to be captured through the VM's serial console. The GRUB menu
itself remains on the VGA display. The Bash step creates `/usr/bin/sh -> bash`
in both roots; invoking Bash as `sh` puts it in POSIX mode.

Dinit initially creates its control socket under the root filesystem's `/run`
directory. The early-filesystems service mounts tmpfs over `/run` and uses
Dinit's `starts-rwfs` notification to make Dinit recreate the socket there.
If an initramfs mounts `/run` before starting Dinit, the service detects that
existing mount and leaves it in place.

The `quiet` option suppresses most routine kernel messages on the console;
the kernel log remains available through the target's `dmesg` command. The
DRM panic screen displays recent log messages after a panic. The console can
switch resolution when the kernel's DRM driver takes over. The initial
system does not use an initramfs: storage and ext4 support needed to mount
the target root are built into the kernel. An initramfs can be added later if
the boot setup needs early userspace for encrypted root, LVM, RAID, or drivers
loaded as modules. The configured virtio network driver is built in, but
userspace network configuration still needs to be added.

The skeleton creates `/root` with mode `0700`, `/tmp` and `/var/tmp` with mode
`1777`, merged-`/usr` links, and basic account files. LSB 5.0 specifies
the `root`, `bin`, and `daemon` user and group names; it requires UID and GID
0 for root but does not assign numeric IDs to `bin` and `daemon`. Crusoe
assigns UID and GID 1 to `bin`, and UID and GID 2 to `daemon`. The skeleton
creates `/etc/passwd`, `/etc/group`, `/etc/shadow`, and `/etc/gshadow` only
when each file is absent; later runs leave existing files untouched. The
initial shadow entries lock the passwords for root, bin, and daemon. The
skeleton also creates the conventional `tty` group (GID 5), used by
util-linux's `wall`. Coreutils supplies `/usr/bin/false` for the non-login
`bin` and `daemon` accounts.

The skeleton links `/var/run` to `/run` and `/var/lock` to `/run/lock`.
Dinit's early-filesystems service creates `/run/lock` during startup.

## Planned target system

The bootable stage is a first foundation, not yet a complete package-managed
buildroot. The eventual RPM build environment needs:

- Binutils and GNU Make; the bootable stage now installs a full multilib GCC
  and its compiler runtimes.
- Basic and source tools such as Bash, Coreutils, Sed, Grep with PCRE2 for
  `-P`, Gawk, Findutils, Diffutils, Patch, Tar, Gzip, Bzip2, XZ, Zstandard,
  zlib, Git, and `file`. Several are already installed by the bootable stage.
- RPM and `rpm-build`, plus package build tools such as Autoconf, Automake,
  Libtool, M4, Bison, Flex, bc, pkgconf, Gettext, Perl, Python, CMake, Meson,
  Ninja, and Texinfo.

The builder's curl is not installed in the target; the target needs its own
curl if it will fetch sources after booting. Each RPM spec should list its
requirements in `BuildRequires`.

Repository tools such as DNF, createrepo_c, and GnuPG/RPM signing support will
be useful when the first RPM repository is ready. They are not needed just to
create RPM files.

Crusoe has selected Dinit as its init and service manager. The bootable target
has Dinit and a first console-shell service; the normal system still needs
services for login, logging, storage, and networking, plus `/etc/fstab`,
hostname and OS-release data, an administrator account, SSH configuration and
host keys, firmware for selected hardware, and packages such as Shadow,
e2fsprogs, procps-ng, timezone data, and managed CA certificates. The CA
bundle copied during bootstrap is initial trust data from the Fedora host; a
Crusoe CA-certificates package should replace it later. A separate logging
service has not been selected yet.

For wired networking, the target needs a network configuration tool that can
use IPv4 DHCP and IPv6 router advertisements; DNS resolution must also be
configured. Portable OpenSSH can use a supported `libcrypto` implementation,
including OpenSSL, and can be built without `libcrypto` with fewer available
cryptographic algorithms. See the
[OpenSSH installation instructions](https://github.com/openssh/openssh-portable/blob/master/INSTALL).
If password authentication is configured through PAM, the target will also
need Linux-PAM and libxcrypt.

## Build files and environment

- `var/cache` stores downloaded source archives and fetched upstream patches.
  `fetch()` checks each cached file against its pinned SHA-256 and refetches it
  if the checksum does not match. The GCC patch lives under
  `bootstrap/bootable/patches`, and the bzip2 patch lives under
  `bootstrap/inchroot/patches`.
- `var/cross` stores the host-side cross-compiler and Crusoe sysroot.
- `var/chroot` is the builder filesystem used for in-chroot work.
- `var/work` stores temporary host-side build files. The full host build
  removes its run directory after success and keeps it after failure.
- In-chroot scripts use temporary directories under `/tmp` and normally remove
  them after a successful step.

Host-side scripts source `bootstrap/common`. It clears inherited compiler,
linker, make, and pkg-config settings and sets a controlled `PATH` with
`var/cross/bin` before the host's system paths. Individual scripts add the
settings they need. Prechroot Binutils and GCC host programs link to bootstrap
Zstandard under `var/cross/lib64`; their RUNPATH points there. The scripts do
not set `LD_LIBRARY_PATH` globally. In-chroot scripts use the builder's own
tools and libraries.

## References

- [Linux userspace headers](https://docs.kernel.org/kbuild/headers_install.html)
- [Linux kernel build requirements](https://docs.kernel.org/process/changes.html)
- [LSB 5.0 required user and group names](https://refspecs.linuxfoundation.org/LSB_5.0.0/LSB-Core-generic/LSB-Core-generic.pdf)
- [RPM spec files and `BuildRequires`](https://rpm.org/docs/latest/manual/spec.html)
