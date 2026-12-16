# Prepare the builder chroot

Scripts in this directory run inside the builder chroot at `var/chroot`. They rebuild or extend the builder filesystem. Most files go under `/usr`; glibc also installs its runtime libraries under `/lib64`. Scripts in `bootstrap/bootable/` build the separate target under `/mnt`.

## What this stage does

The host-side `bootstrap/build` creates the initial builder with the Crusoe cross-compiler. In-chroot steps rebuild and extend that builder from source in dependency order, using its own compiler and libraries. They install into the builder filesystem; they do not install into the target at `/mnt`.

The initial tools remain available while their replacements are built. The steps run in dependency order:

1. Install Linux userspace headers and zlib, then build ncurses. Ncurses provides terminal handling and terminfo data for the builder, as well as pkg-config files for later builds.
2. Build Perl, then Texinfo. Texinfo needs Perl, and its interactive `info` reader uses ncurses for terminal handling. Texinfo also provides `makeinfo`, which the later Binutils, bc, glibc, and GCC builds use to generate their Info manuals.
3. Rebuild Binutils, then build M4, Bison, Flex, bc, and pkgconf. Flex and bc are used by kernel builds; M4, Bison, Flex, bc, and pkgconf are also used when building other software. The pkgconf build provides the `pkg-config` command name.
4. Build Python, then rebuild glibc and GCC. Glibc's build requires Python.
5. Rebuild Bash with the builder's GCC. This updates Bash's pkg-config file to
   name the builder compiler instead of the host cross-compiler and sysroot.
   Bash runs last because this step replaces the shell binary used by the
   builder.

Perl is available for Texinfo and other builder-side scripts. It is built with thread support and a shared `libperl` library; Texinfo's compiled extensions use that library. Thread support is available to Perl programs that need it, while ordinary Perl scripts do not require it.

This Perl installation belongs to the builder. If the target under `/mnt` needs Perl for its RPM tools or package recipes, it will have a separate Perl build.

The GCC rebuild uses C++17 for its first bootstrap stage because the bundled ISL 0.28 build includes a C++17 test. A small local patch changes GCC's stage-one `-std=c++14` setting to `-std=c++17` in both `configure.ac` and the generated `configure` script. This affects the GCC bootstrap build; it does not change the default language mode of the installed `g++`.

Glibc's build requires Python. The builder's Python is installed with its shared library so it can run with the builder's dynamic linker. Optional modules that need libraries not present in the builder are omitted. Python's test modules and `pip` are not installed.

## Workflow

From the project directory on the Fedora host, build the initial builder and enter it. `/dev/vdb2` is the current test root partition; substitute your target root partition if it differs.

```bash
./bootstrap/build
sudo ./bootstrap/enter-chroot /dev/vdb2
```

Inside the chroot, `/bootstrap/build` runs both stages by default. Pass `--inchroot` to run only the builder steps, or `--bootable` to run only the target steps. Passing both options, or no options, runs both stages. The steps run in the order listed in `bootstrap/build-inchroot`.

The source cache is available at `/bootstrap/sources`, the shared version list is at `/bootstrap/versions`, and the common `fetch()` helper is available at `/bootstrap/fetch`. Host-side scripts use `var/cache`; inside the chroot, that same directory is available at `/bootstrap/sources`. The helper reuses cached archives or downloads and verifies missing ones.

The builder's `/usr/bin/curl` uses wolfSSL for HTTPS. On entry, `enter-chroot` copies the host's DNS settings and CA bundle into the builder. You can use curl to download sources without leaving the chroot; save them in `/bootstrap/sources` so builder and target steps can reuse them.

## After a full rebuild

Every host-side run of `./bootstrap/build` recreates the initial builder and cross-compiler. Enter the new builder and repeat this preparation stage before building the target.
