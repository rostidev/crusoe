# Prepare the builder chroot

Scripts in this directory run inside the builder chroot at `var/chroot`. They rebuild or extend the builder filesystem. Most files go under `/usr`; glibc also installs its runtime libraries under `/lib64`. Scripts in `bootstrap/bootable/` build the separate target under `/mnt`.

## What this stage does

The host-side `bootstrap/build` creates the initial builder with the Crusoe cross-compiler. In-chroot steps rebuild and extend that builder from source in dependency order, using its own compiler and libraries. They install into the builder filesystem; they do not install into the target at `/mnt`.

The initial tools remain available while their replacements are built. Current steps install Linux userspace headers and zlib, rebuild Binutils, install M4 and Bison, build Python, and rebuild glibc and GCC. They also install Perl for builder-side scripts such as kernel builds. This Perl build enables thread support and installs a shared `libperl` library, which lets compiled programs run Perl code. Most Perl scripts use neither feature. Texinfo remains a planned addition.

This Perl installation belongs to the builder. If the target under `/mnt` needs Perl for its RPM tools or package recipes, it will have a separate Perl build.

The GCC rebuild uses C++17 for its first bootstrap stage because the bundled ISL 0.28 build includes a C++17 test. A small local patch changes GCC's stage-one `-std=c++14` setting to `-std=c++17` in both `configure.ac` and the generated `configure` script. This affects the GCC bootstrap build; it does not change the default language mode of the installed `g++`.

Python is needed by glibc's build process. This builder copy is built with the libraries currently available; optional modules that need other libraries are omitted. Python's test modules and `pip` are not installed.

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
