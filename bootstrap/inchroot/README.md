# Prepare the builder chroot

Scripts in this directory run inside the builder chroot at `var/chroot`. They
rebuild or extend the builder filesystem. The builder and target use the same
merged-`/usr` multilib layout: 32-bit libraries are installed under `/usr/lib`,
64-bit libraries under `/usr/lib64`, and the matching `/lib` paths point into
those directories. GCC supports the x86_64 and 32-bit x86 ABIs (`-m64` and
`-m32`); x32 is not enabled.

## What this stage does

The host-side `bootstrap/build` creates the initial builder with the Crusoe cross-compiler. In-chroot steps rebuild and extend that builder from source in dependency order, using its own compiler and libraries. They install into the builder filesystem; they do not install into the target at `/mnt`.

The initial tools remain available while their replacements are built. The steps run in dependency order:

1. Install Linux userspace headers and build zlib and ncurses. The headers
   come from the pinned kernel source with `ARCH=x86_64`; the bootable kernel
   step later exports the same headers into the target. Ncurses provides
   terminal handling and terminfo data for the builder, as well as pkg-config
   files for later builds.
2. Build Perl, then Texinfo. Texinfo needs Perl, and its interactive `info` reader uses ncurses for terminal handling. Texinfo also provides `makeinfo`, which later Binutils, bc, glibc, and GCC builds use to generate their Info manuals.
3. Rebuild Binutils with x86_64 and 32-bit x86 ELF support, then build M4,
   Bison, Flex, bc, and pkgconf. Flex and bc are used by kernel builds. M4, Bison,
   Flex, bc, and pkgconf are also used when building other software. The
   pkgconf build provides the `pkg-config` command name.
4. Build OpenSSL and bzip2. OpenSSL uses Perl and Text::Template 1.61 from its
   pinned CPAN archive. Bzip2 provides the command-line tools that `tar` uses to
   unpack elfutils' `.tar.bz2` source archive, plus the header and libraries that
   Python's `bz2` module needs.
5. Build Python, rebuild glibc for both ABIs, then rebuild GCC with the
   matching multilib layout. Glibc's build requires Python. Building Python
   after OpenSSL and bzip2 enables its `ssl` and `bz2` modules. GCC is built
   against the glibc rebuilt natively in this stage; the bootable stage later
   builds and installs its final glibc into the target.
6. Build elfutils for `libelf`, which the kernel's `objtool` build tool needs.

The inchroot stage leaves Bash at its existing chroot-stage build. The
bootable stage builds Bash after its ncurses step and installs that same build
into both the builder and target. It also builds GRUB and installs that build
into both roots, then uses the builder's utilities and BIOS images to install
the target bootloader.

OpenSSL, ncurses, and glibc remain inchroot builds because later builder steps
need them: Python uses OpenSSL and ncurses, and GCC is built against the native
inchroot glibc. The bootable stage builds its final glibc for the target and
installs its OpenSSL, ncurses, zlib, XZ, Zstandard, and kmod builds into both
roots. It builds kmod after the compression libraries and before the kernel,
so the same compression-enabled kmod provides `depmod` to `modules_install`
and module tools to the target. An `--inchroot`-only run does not install
kmod; run the bootable stage to add it to the builder and target.

Perl is available for Texinfo and other builder-side scripts. It is built with thread support and a shared `libperl` library. Programs can use that library to embed Perl or build compiled Perl extensions; ordinary Perl scripts do not require thread support.

This Perl installation belongs to the builder. If the target under `/mnt` needs Perl for its RPM tools or package recipes, it will have a separate Perl build.

The elfutils step installs the `eu-*` tools and the ELF and DWARF libraries in
the builder. Debuginfod client and server support are disabled because this
builder does not use them. The target does not need these tools or libraries
just to run the kernel.

The bzip2 build applies an upstream fix to `bzip2recover` that is missing from
the pinned 1.0.8 release.

The GCC rebuild uses C++17 for its first bootstrap stage because the bundled ISL 0.28 build includes a C++17 test. A small local patch changes GCC's stage-one `-std=c++14` setting to `-std=c++17` in both `configure.ac` and the generated `configure` script. This affects GCC's bootstrap build, not the default language mode of the installed `g++`. GCC's multilib configuration maps `-m32` to `/usr/lib` and the native x86_64 ABI to `/usr/lib64`; no local patch changes those paths.

The builder's Python is installed with its shared library so it can run with the builder's dynamic linker. Its `ssl` and `bz2` modules use the builder's OpenSSL and bzip2 libraries. Optional modules that need other libraries not present in the builder are omitted. Python's test modules and `pip` are not installed.

The builder skeleton includes root user and group entries, plus `/root` with
mode `0700` to match the account's home directory.

OpenSSL and its headers are installed in the builder because Kbuild's `certs/extract-cert` host tool links against `libcrypto`. The OpenSSL install also provides its default configuration at `/etc/ssl/openssl.cnf`. The OpenSSL step installs Text::Template 1.61 with Perl's module build system, so Perl finds it ahead of the older copy bundled in OpenSSL's source. OpenSSL is not installed into the separate target under `/mnt` by this stage.

The bootable GRUB step builds GRUB's native utilities and BIOS images once and
installs that build into both roots. It then runs the builder's `grub-install`
for the whole disk containing the partition mounted at `/mnt`. Each run writes
GRUB's BIOS boot code to that disk's MBR and embedding area and creates the
target's modules and core image. The script reports the detected disk before
installation. GRUB's platform images live under `/usr/lib/grub/i386-pc`; they
are BIOS boot data, not shared libraries. With `--prefix=/usr`, GRUB's default
`libdir` places them there even on x86_64 systems.

## Running this stage

Host-side build and chroot-entry instructions are in
[bootstrap/README.md](../README.md). Inside the chroot, run
`/bootstrap/build --inchroot` to run this stage. Use `--bootable` to skip the
inchroot stage and run the target foundation steps. Selected bootable builds
also update the builder.

The source cache is available at `/bootstrap/sources`, the shared version list is at `/bootstrap/versions`, and the common `fetch()` helper is available at `/bootstrap/fetch`. Host-side scripts use `var/cache`; inside the chroot, that same directory is available at `/bootstrap/sources`. The helper reuses cached archives or downloads and verifies missing ones.

The builder's `/usr/bin/curl` uses wolfSSL for HTTPS. On entry, `enter-chroot` copies the host's DNS settings and CA bundle into the builder. You can use curl to download sources without leaving the chroot; save them in `/bootstrap/sources` so builder and target steps can reuse them.
