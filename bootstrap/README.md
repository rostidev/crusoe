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
  - [Build order and installation layout](#build-order-and-installation-layout)
  - [Libraries and ABI layout](#libraries-and-abi-layout)
  - [Account tools and authentication](#account-tools-and-authentication)
  - [Dinit and early boot](#dinit-and-early-boot)
  - [Power-button shutdown](#power-button-shutdown)
  - [Kernel, modules, and boot files](#kernel-modules-and-boot-files)
- [First boot and current disk setup](#first-boot-and-current-disk-setup)
  - [GRUB and kernel boot](#grub-and-kernel-boot)
  - [Dinit control socket and console](#dinit-control-socket-and-console)
  - [Initial accounts and security](#initial-accounts-and-security)
- [Verify the bootable image](#verify-the-bootable-image)
- [Planned target system](#planned-target-system)
- [Build files and environment](#build-files-and-environment)
- [References](#references)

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
`1777`. Both the builder and bootable target use the shared Readline settings
in `bootstrap/shared/files/inputrc`: Delete removes the character under the
cursor, and Up and Down search command history.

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
| `/bootstrap/shared` | Static files shared by build stages | Bind mount of `bootstrap/shared` |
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

The bootable skeleton is intended to run once on a fresh target. Rerunning it
truncates `/var/log/wtmp` and `/var/log/btmp`, erasing their existing
contents.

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
3. Build M4, Bison, and Flex.
4. Rebuild Binutils.
5. Build bc, pkgconf, OpenSSL, bzip2, and Python.
6. Rebuild glibc for both ABIs.

This order matters because the rebuilt `ar` and `ranlib` need Flex's `libfl`
library in order to start. M4, Bison, and Flex therefore build first with the
initial chroot Binutils. Once Flex is installed, its step refreshes the
builder's library cache (its index of shared libraries) so those commands can
find the library. The rebuilt Binutils is then used for every later package,
including glibc.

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

### Build order and installation layout

The bootable scripts run inside the builder and install the initial target
under `/mnt`. Every bootable-stage build installs its result into that target;
steps may also install into the builder when later builds need it there. Their
current order is:

1. Create the target skeleton, including the shared Readline settings, and
   build GCC.
2. Build OpenSSL and the target CA bundle.
3. Build zlib, XZ, Zstandard, and target bzip2, then build M4 and Flex,
   followed by kmod with zlib, XZ, and Zstandard support.
4. Build elfutils, export kernel headers, then build the kernel and modules.
5. Build target glibc for both ABIs, then Binutils, ncurses for both ABIs,
   Bash, and Coreutils.
6. Build Python and iproute2, then Meson, Ninja, libxcrypt, and Linux-PAM.
   Build util-linux and Shadow with one provider for each account utility.
   Install the target PAM policy, build libcap, acpid, and Dinit, install the
   initial Dinit configuration, then build GRUB and install its BIOS boot code
   on the disk containing the target partition mounted at `/mnt`.

GCC, OpenSSL, zlib, XZ, Zstandard, kmod, elfutils, ncurses, Bash, Coreutils,
Meson, Ninja, libxcrypt, Linux-PAM, and libcap are built in this stage and
installed into both the builder and target. This makes the builder use the
same build output as the target. Bzip2 is built for both ABIs and installed
into the target only; the inchroot build remains the builder's 64-bit bzip2.
Python is built for the target only; the builder already has Python from the
inchroot stage. Python, Meson, and Ninja are native 64-bit build tools in the
target. The other target-only installs are glibc, the kernel, the CA bundle,
M4, Flex, Binutils, iproute2, util-linux, Shadow, acpid, and Dinit. The PAM
policy and initial Dinit configuration are installed only into the target by
separate configuration scripts. GRUB's native utilities and BIOS files are
installed into both roots; its `grub-install` command runs in the builder and
writes the target disk's boot code.

The target's Binutils programs are 64-bit executables, but they can assemble
and link both 64-bit and 32-bit x86 programs for later package builds.

The target also needs its own M4 and Flex. Flex calls M4 while generating a
scanner and installs `libfl`, which `ar` and `ranlib` need in order to start.
The Flex step refreshes the target's library cache so those commands can find
`libfl`. M4 and Binutils add no new shared libraries, so they need no separate
cache refresh.

The iproute2 package installs `ip`, `ss`, `tc`, `bridge`, and related tools in
`/usr/sbin` through the merged-/usr `/sbin` symlink, with `tc` data files in
`/usr/lib64/tc`. Optional external libraries are disabled for this initial
package. It follows Python because `routel` needs Python and finds `ip` through
`PATH`. These tools inspect and manually configure networking; DHCP and
boot-time network setup remain separate later steps.

The GCC build applies
[`gcc-stage1-cxx17.patch`](bootable/patches/gcc-stage1-cxx17.patch). It changes
GCC's first bootstrap stage from C++14 to C++17 because the bundled ISL build
includes a C++17 test; it does not change the installed `g++` language mode.
The same native GCC build is installed into the builder and staged into the
target, including its compiler runtimes.

### Libraries and ABI layout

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
provides the `libtinfo` name that Bash's configure script probes. Python, Bash,
Coreutils, iproute2, and util-linux are currently built for the native 64-bit
ABI.
The bootable Coreutils build follows OpenSSL with support enabled, so it links
against the `libcrypto` build installed in both roots. Its configure step sets
`FORCE_UNSAFE_CONFIGURE=1` because Coreutils refuses to configure as root by
default and this in-chroot build runs as root.

The bootable dependency set does not build libffi or SQLite. Since CPython
discovers some optional modules from installed headers and libraries, this
stage does not promise the `_ctypes` or `_sqlite3` modules; package builds that
need them must add those dependencies and rebuild Python.

### Account tools and authentication

The target's util-linux build requests the upstream all-programs set, with
Linux-PAM already installed in the builder so its PAM-aware account tools can
be built. It disables NLS, Python bindings, and systemd integration. util-linux
provides `login`, `su`, `runuser`, `chfn`, `chsh`, `nologin`, `newgrp`,
`sulogin`, and `vipw`. Shadow disables those overlapping programs and its
legacy `faillog` tool; it supplies `passwd` and the remaining account-
management commands. The util-linux set also includes commands such as
`dmesg`, `mount`, `blkid`, `lsblk`, `findmnt`, `agetty`, `wall`, and `kill`.

The build explicitly marks `chfn`, `chsh`, and `newgrp` setuid root (mode
`4755`), because util-linux's install rules do not do this. This allows
unprivileged account and group changes while preserving the configured
authentication and group-membership checks.

Linux-PAM and libxcrypt provide the authentication modules and password
hashing; both libraries are built for the 32-bit and 64-bit ABIs in the
builder and target. Python runs Meson, and Ninja executes the generated build
rules. The builder uses its inchroot Python for this build; the target gets
Python, Meson, and Ninja for future RPM package builds. Shadow is built with
PAM support and yescrypt. Its PAM-enabled `passwd` uses the installed policy.
The bootable PAM policy is installed after util-linux and Shadow so it
explicitly configures the selected providers. In the target, `unix_chkpwd` is
installed setuid root so PAM can verify shadow passwords for non-root callers.
Crusoe does not build Shadow's legacy `faillog`; account lockout uses
Linux-PAM's `pam_faillock` module and `faillock` command instead.
The separate `runuser` and `runuser-l` PAM services provide session handling.
They use a `pam_rootok` authentication stub and do not request a password.

Console login, `su`, `chfn`, and `chsh` lock an account after five consecutive
failed authentications within 15 minutes. Regular accounts unlock after 10
minutes; root is also subject to lockout, with a 5-minute timeout. The policy
keeps the initial empty root password exception only for console login.
Failure tallies live under `/run/faillock`, which is on tmpfs, so lockouts
clear on reboot. The early-filesystems service creates that directory owned by
root with mode `0755` before starting the login prompt. The `silent` setting
suppresses the module's lock message, while `required` lets the ordinary
password prompt run before denying a locked authentication.

Crusoe currently uses its downstream Shadow 4.21.1 release carrying
[PR #1866](https://github.com/shadow-maint/shadow/pull/1866), pinned by the
release tarball's SHA-256 in `versions`. The downstream configure options let
the build omit commands provided by util-linux and the legacy `faillog`.

### Dinit and early boot

The bootable stage builds libcap's native 64-bit library and development files
before Dinit. Dinit is compiled with support for shutdown, cgroups,
capabilities, I/O priority, OOM score adjustment, utmpx, and supplementary
group initialization. After both acpid and Dinit are built, the separate
`dinit-config` script installs the initial service graph. The target gets a
`boot` service that starts console login and acpid after early filesystem
setup.

That setup mounts `/proc`, `/sys`, `/dev`, `/dev/pts`, `/dev/shm`, and `/run`,
then creates `/run/lock` and `/run/udev`, the root-owned `/run/faillock` tally
directory, and `/run/utmp` for current-session accounting. The utmp file is
owned by `root:utmp` with mode `0664`. It skips filesystems that are already
mounted, so an initramfs can take over that early mount work later.
Dinit's `starts-rwfs` notification makes it reopen its control socket after
`/run` is mounted. If the root is later mounted read-only for a filesystem
check, move that notification to a dedicated root-remount service after the
check and before normal services start.

The console-login service runs util-linux's `agetty`, which starts util-linux's
PAM-aware `login`. Its `console` port argument is relative to `/dev` and
therefore selects `/dev/console`; passing an absolute `/dev/console` path would
be incorrect. Dinit restarts `agetty` after logout, leaving Dinit running as
PID 1.

Dinit records boot time through `starts-rwfs`, and `login` updates utmp and
wtmp after successful authentication. The skeleton also creates persistent
`/var/log/wtmp` and `/var/log/btmp` files for `last` and `lastb`.

### Power-button shutdown

The target-only acpid build installs `/usr/sbin/acpid`,
`/usr/bin/acpi_listen`, and the upstream `/usr/sbin/kacpimon` diagnostic tool.
The separate `dinit-config` script installs the service and power-button
policy. The `acpid` service starts after `early-filesystems`, is a dependency
of `boot`, and runs acpid in the foreground with event logging to
`/var/log/acpid.log`. Its event socket is restricted to root. The `-L` path is
an event-processing inhibit file rather than a conventional daemon lock:
acpid ignores events while it exists. The inhibit file and socket live directly
under root-owned `/run`, avoiding the default inhibit-file location in
world-writable `/run/lock`. If acpid crashes, Dinit restarts it after one second
without rolling back `boot` or `console-login`.

The `/etc/acpi/events/power-button` rule accepts both `button/power...` and
`button power...` kernel event formats. Its action runs
`/usr/libexec/crusoe-power-button`, which atomically creates the `0700`
guard `/run/crusoe-power-button.shutdown` to suppress repeated presses
while shutdown is pending. The first event invokes Dinit's existing
`/usr/sbin/poweroff`; a failed invocation is reported and removes the guard
when possible so a later press can retry. Unexpected guard-creation errors are
reported instead of being treated as duplicate presses. The poweroff path
preserves Dinit's service rollback, process termination, swap disable,
filesystem unmount, and final kernel poweroff.

The generated kernel already includes ACPI, the ACPI button driver, input,
and evdev support. No elogind, D-Bus, or Polkit stack is required for this
minimal power-button policy. Manual `poweroff` validates the shutdown path
independently; QEMU's `system_powerdown` monitor command validates the
complete ACPI event path.

### Kernel, modules, and boot files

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
IPv4, IPv6, automatic `/dev` population, and 32-bit x86 execution. TCP, UDP,
and raw socket diagnostics for IPv4 and IPv6, plus UNIX-domain socket
diagnostics, are enabled for the `ss` command; unrelated socket diagnostics
remain disabled. It also enables framebuffer
console support and VESA DRM. `CONFIG_DRM_PANIC_SCREEN` is set to `kmsg`, so
the DRM panic screen displays recent kernel log messages after a panic.
Kbuild receives the builder's OpenSSL and elfutils libraries for host tools.
The target kernel itself does not need OpenSSL at runtime.

## First boot and current disk setup

### GRUB and kernel boot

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
login. A separate direct-shell entry passes `init=/bin/sh` to retain a recovery
path. Both boot modes also have serial-console variants that pass
`console=ttyS0,115200n8` instead of `console=tty0`, allowing boot and shell
interaction to be captured through the VM's serial console. The GRUB menu
itself remains on the VGA display. The Bash step creates `/usr/bin/sh -> bash`
in both roots; invoking Bash as `sh` puts it in POSIX mode.

### Dinit control socket and console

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
loaded as modules. The configured virtio network driver is built in and
iproute2 provides manual configuration tools, but automatic userspace network
configuration still needs to be added.

### Initial accounts and security

The skeleton creates `/root` with mode `0700`, `/tmp` and `/var/tmp` with mode
`1777`, merged-`/usr` links, and basic account files. LSB 5.0 specifies the
`root`, `bin`, and `daemon` user and group names; it requires UID and GID 0 for
root but does not assign numeric IDs to `bin` and `daemon`. Crusoe assigns UID
and GID 1 to `bin`, and UID and GID 2 to `daemon`.

The skeleton creates `/etc/passwd`, `/etc/group`, `/etc/shadow`, `/etc/gshadow`,
and `/etc/shells` only when each file is absent. Its group database includes
`utmp` with GID 22. The initial `/etc/shells` lists `/bin/sh`, `/bin/bash`,
`/usr/bin/sh`, and `/usr/bin/bash`, allowing `chsh` to validate those installed
shells.

For login history, it also creates `/var/log/wtmp` and `/var/log/btmp`
files. On a fresh image, both are owned by `root:utmp`: `/var/log/wtmp` uses
mode `0664`, while `/var/log/btmp` uses `0660`.

The initial root password is empty, while the bin and daemon passwords remain
locked. The PAM login policy permits an empty password only for root and only
on a terminal listed in `/etc/securetty` (`console`, `tty0`, or `ttyS0`). On
the first Dinit login, enter `root` and submit an empty password, then run
`passwd` to set a password. PAM stores new passwords with yescrypt. Until a
password is set, root can log in with a blank password on those local consoles.
Five failed attempts within 15 minutes temporarily lock root out for five
minutes.

The direct-shell GRUB recovery entries bypass login and PAM. This bootstrap
system is intended for controlled local bring-up: anyone with physical console
access can use the blank-password login, and anyone able to use the direct-shell
GRUB entries can bypass PAM. Set a root password and restrict console and
boot-menu access before using it in a less trusted setting.

The skeleton also creates the conventional `tty` group (GID 5), used by
util-linux's `wall`. Coreutils supplies `/usr/bin/false` for the non-login `bin`
and `daemon` accounts.

The skeleton links `/var/run` to `/run` and `/var/lock` to `/run/lock`.
Dinit's early-filesystems service creates `/run/lock` during startup.

## Verify the bootable image

After a build, you can check the image before booting it. Run these commands
inside the builder chroot with the target mounted at `/mnt`.

Validate the Dinit service definitions from within the target root:

```bash
chroot /mnt /usr/bin/dinit-check -d /etc/dinit.d \
  console-login acpid boot early-filesystems
```

A successful check reports `No problems found.` Confirm the acpid executables,
event rule, and handler permissions as well:

```bash
stat -c '%A %a %U:%G %n' \
  /mnt/usr/sbin/acpid /mnt/usr/bin/acpi_listen /mnt/usr/sbin/kacpimon \
  /mnt/usr/libexec/crusoe-power-button \
  /mnt/etc/acpi/events/power-button
grep -E '^(event|action)=' /mnt/etc/acpi/events/power-button
```

The executables and handler should be `root:root` with mode `0755`; the event
rule should be `root:root` with mode `0644`. Next, confirm the console login
command and account-tool permissions:

```bash
grep '^command =' /mnt/etc/dinit.d/console-login
stat -c '%A %a %U:%G %n' \
  /mnt/usr/bin/chfn /mnt/usr/bin/chsh /mnt/usr/bin/newgrp
```

The command should end in `/usr/bin/login console`, and all three tools should
be `root:root` with mode `4755`. Check the accounting group and persistent
files as well:

```bash
grep '^utmp:' /mnt/etc/group
stat -c '%A %a %U:%G %n' \
  /mnt/var/log/wtmp /mnt/var/log/btmp
```

The group entry should be `utmp:x:22:`. The wtmp file should be `root:utmp`
with mode `0664`, and btmp should be `root:utmp` with mode `0660`. You can also
confirm that the target reads its shell list correctly:

```bash
chroot /mnt /usr/bin/chsh --list-shells
```

Confirm that both environments received the same Readline settings:

```bash
cmp /bootstrap/shared/files/inputrc /etc/inputrc
cmp /bootstrap/shared/files/inputrc /mnt/etc/inputrc
stat -c '%A %a %U:%G %n' /etc/inputrc /mnt/etc/inputrc
```

Both `cmp` commands should produce no output, and both files should have mode
`0644`. The target file should be `root:root`; builder ownership depends on the
user who ran the host-side build.

Next, check that the target's native build tools start successfully. These
commands run from the builder, but each `chroot` command executes a program
from the target:

```bash
for tool in m4 flex as ld ar ranlib; do
  chroot /mnt "/usr/bin/$tool" --version
done
```

Each command should print a version and exit successfully.

Check the iproute2 commands and their target configuration and data files as
well:

```bash
for tool in ip ss tc bridge; do
  chroot /mnt "/usr/sbin/$tool" -V
done
chroot /mnt /usr/sbin/ip -brief link
chroot /mnt /usr/sbin/ip -brief address
test -f /mnt/usr/share/iproute2/rt_tables
test -f /mnt/usr/lib64/tc/normal.dist
```

These `chroot` commands use the builder's running kernel. After booting the
target with its own kernel, repeat the link and address checks and validate
IPv4 and IPv6 TCP, UDP, and RAW inspection and UNIX-domain socket inspection
without monitoring warnings:

```bash
ss -4 -t
ss -6 -t
ss -4 -u
ss -6 -u
ss -4 -w
ss -6 -w
ss -x
```

Then check the `libfl` library installed by Flex and used by Binutils:

```bash
chroot /mnt /usr/sbin/ldconfig -p | grep libfl
chroot /mnt /usr/bin/ldd /usr/bin/ar /usr/bin/ranlib
readelf -d /mnt/usr/bin/ar | grep NEEDED
readelf -d /mnt/usr/bin/ranlib | grep NEEDED
```

The cache output should include `libfl.so.2`, and `ldd` should not report
`not found`. In both `readelf` outputs, `libfl.so.2` should appear in the
program's list of required libraries. This confirms that `ar` and `ranlib` use
libraries from the target rather than depending on the builder's filesystem.

To check behavior rather than just installation, try real work with the tools:

- Assemble, link, and run a small program in both 64-bit and 32-bit x86 modes.
- Create and index a small archive with `ar` and `ranlib`.
- Generate, compile, and run a small Flex scanner linked with `-lfl`.

These tests exercise the target's M4, Flex, Binutils, and libfl together and
can catch problems that a successful build or version check would miss.

Finally, boot the serial-console Dinit entry for a runtime smoke test. Confirm
that the login prompt appears and remains stable. On a fresh image, log in as
`root` with an empty password, set a root password with `passwd`, and create a
password-protected test user before testing `chfn`, `chsh`, and `newgrp` as that
user.

After logging in, `last` should show the session and `last reboot` should show
boot records. `who` should show the current session, and `lastb` should read
btmp (initially empty until a failed login is recorded). Log out and back in,
then reboot to confirm that subsequent records are appended and history
persists.

Confirm that `dinitctl status acpid` reports a started service and inspect
`/var/log/acpid.log`. To test the physical-event path, issue `system_powerdown`
in the QEMU monitor. The log should record the button event and action,
followed by the same orderly Dinit rollback and kernel poweroff as manual
`poweroff`.
Issuing repeated `system_powerdown` commands during rollback should not start
competing shutdowns. Reboot afterward and check the filesystem and login
history.

## Planned target system

The bootable stage is a first foundation, not yet a complete package-managed
buildroot. The eventual RPM build environment needs:

- GNU Make is still needed. The bootable stage already provides Binutils, M4,
  Flex, a full multilib GCC, and its compiler runtimes.
- Basic and source tools such as Bash, Coreutils, Sed, Grep with PCRE2 for
  `-P`, Gawk, Findutils, Diffutils, Patch, Tar, Gzip, Bzip2, XZ, Zstandard,
  zlib, Git, and `file`. Several are already installed by the bootable stage.
- RPM and `rpm-build`, plus package build tools such as Autoconf, Automake,
  Libtool, Bison, bc, pkgconf, Gettext, Perl, Python, CMake, Meson, Ninja,
  and Texinfo.

The builder's curl is not installed in the target; the target needs its own
curl if it will fetch sources after booting. Each RPM spec should list its
requirements in `BuildRequires`.

Repository tools such as DNF, createrepo_c, and GnuPG/RPM signing support will
be useful when the first RPM repository is ready. They are not needed just to
create RPM files.

Crusoe has selected Dinit as its init and service manager. The bootable target
has Dinit and a first PAM-backed root console login; a regular system still
needs services for logging, storage, and networking, plus `/etc/fstab`,
hostname and OS-release data, non-root accounts, SSH configuration and host
keys, firmware for selected hardware, and packages such as e2fsprogs,
procps-ng, timezone data, and managed CA certificates. The CA
bundle copied during bootstrap is initial trust data from the Fedora host; a
Crusoe CA-certificates package should replace it later. A separate logging
service has not been selected yet.

For wired networking, iproute2 is available for manual setup, but the target
still needs a network configuration tool that can use IPv4 DHCP and IPv6
router advertisements; DNS resolution must also be configured. Portable
OpenSSH can use a supported `libcrypto` implementation, including OpenSSL,
and can be built without `libcrypto` with fewer available cryptographic
algorithms. See the
[OpenSSH installation instructions](https://github.com/openssh/openssh-portable/blob/master/INSTALL).
Linux-PAM and libxcrypt are already present for the initial local login. Other
PAM-aware programs added later will need their own service policies.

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
