# Crusoe bootstrap

The bootstrap builds a temporary chroot for building software, then uses it to install Crusoe's first bootable system. The builder lives in `var/chroot`; the target root is mounted at `/mnt` while target software is being installed.

## Build the initial builder chroot

Run this on the Fedora host:

```bash
./bootstrap/build
```

The main outputs are:

- `var/cross` holds a cross-compiler. It runs on Fedora and produces programs for Crusoe.
- `var/chroot` is the initial builder environment. The scripts in `bootstrap/chroot/` use the cross-compiler to install its first set of tools.

The initial builder includes Bash, glibc, GCC, Binutils, GNU Make, common shell tools, `rsync`, wolfSSL, and curl. Curl uses wolfSSL for HTTPS. The kernel-header install step uses the builder's `rsync`. Package versions and build options are in `bootstrap/versions` and the scripts under `bootstrap/chroot/`.

The builder also installs a Crusoe Readline configuration for Bash: Delete removes the character under the cursor, and the up and down arrows search command history.

The wolfSSL source archive does not include a generated `configure` script. Its `autogen.sh` creates one during the build, so install Autoconf, Automake, and Libtool on Fedora:

```bash
sudo dnf install autoconf automake libtool
```

Each host-side run of `./bootstrap/build` removes and recreates `var/cross` and `var/chroot`. Exit the builder chroot before starting another host build.

## Enter the builder chroot

The current test root partition is `/dev/vdb2`. Replace it with the root partition you intend to use:

```bash
sudo ./bootstrap/enter-chroot /dev/vdb2
```

To erase that partition and create a fresh ext4 filesystem labeled `CRUSOE_ROOT`, add `--format`:

```bash
sudo ./bootstrap/enter-chroot --format /dev/vdb2
```

Without `--format`, the existing filesystem is mounted as-is.

Inside the chroot, `/` is the builder environment from `var/chroot`. `enter-chroot` also mounts the target partition at `/mnt` and provides these paths:

| Path inside the chroot | What it provides |
| --- | --- |
| `/dev`, `/proc`, `/sys` | Host device and kernel interfaces needed by programs in the chroot |
| `/run` | Temporary runtime files for the chroot session |
| `/bootstrap/build` | Executable entry point for rebuilding the builder and building the target |
| `/bootstrap/sources` | The project's cached source archives and patches |
| `/bootstrap/fetch` | Helper used by host and in-chroot builds to download and verify source archives |
| `/bootstrap/versions` | The project's version and checksum list |
| `/bootstrap/inchroot` | Scripts for rebuilding and extending the builder |
| `/bootstrap/bootable` | Scripts for building the system under `/mnt` |
| `/mnt` | The target root filesystem |

On entry, `enter-chroot` copies the host's DNS settings to `/etc/resolv.conf` and its CA bundle to `/etc/ssl/cert.pem`. Curl uses these files to resolve download hosts and verify HTTPS certificates. They remain in the builder after exit and are refreshed the next time you enter; the listed mounts are removed when you exit.

## Build order inside the chroot

When entering the chroot, `enter-chroot` copies `bootstrap/build-inchroot` to `/bootstrap/build` and the shared download helper to `/bootstrap/fetch`. That entry point runs two stages in order:

- **Builder stage:** It installs Linux userspace headers, zlib, and ncurses,
  then builds Perl and Texinfo. Texinfo uses Perl and ncurses; it also provides
  `makeinfo` for the later Binutils, bc, glibc, and GCC builds. The stage then
  rebuilds Binutils, builds M4, Bison, Flex, bc, and pkgconf, builds Python, and
  rebuilds glibc and GCC. It rebuilds Bash last with the builder's GCC, so
  `bash.pc` uses the builder compiler instead of the host cross-compiler and
  sysroot.
- **Target stage:** `/bootstrap/bootable/skeleton` creates the target's directory structure, and `/bootstrap/bootable/headers` installs Linux userspace headers. More target steps will be added in dependency order.

By default, `/bootstrap/build` runs both stages: it rebuilds the builder, then builds the target. Pass `--inchroot` to run only the builder rebuild steps, or `--bootable` to run only the target steps. Passing both options is equivalent to running the command with no options.

The builder scripts install into the builder filesystem. Most files go under `/usr`; glibc also installs its runtime libraries under `/lib64`. The bootable scripts install into `/mnt`. Tools installed in the builder do not automatically become part of the target. In particular, the builder's curl is available for downloads during the in-chroot stage; the target will need its own curl installation if it is to download sources after booting.

## Build environment

Host-side build scripts use `bootstrap/common` to set a controlled build environment. It clears inherited compiler and linker settings, `make` flags, `pkg-config` settings, library-search variables, and install-directory overrides such as `DESTDIR`. This prevents settings from the shell that started the build from silently changing how packages are built or where they install.

Those scripts set an explicit `PATH`, with tools in `var/cross/bin` before the host's standard system directories. They do not set a process-wide `LD_LIBRARY_PATH`. The bootstrap Binutils and GCC programs that run on Fedora and need Zstd are configured to find it in `var/cross/lib64` when they run. This avoids making unrelated host commands or Crusoe programs accidentally load the bootstrap Zstd library.

Package-specific settings are supplied by the relevant build script. In-chroot scripts use the builder's own tools and libraries.

The current disk layout and BIOS boot plan are described in `bootstrap/bootable/README.md`.

## Build files

- `var/cache` stores downloaded source archives and patches.
- `var/cross` stores the host-side cross-compiler and the Crusoe sysroot: the headers and libraries it uses when building Crusoe programs.
- `var/chroot` is the builder filesystem used for in-chroot work. Its `/tmp`
  is writable by all users and has the sticky bit set for temporary build
  files.
- `var/work` holds temporary files for host-side builds. `bootstrap/build`
  creates a fresh `run-N` directory here, removes it after a successful build,
  and leaves it in place if a step fails. The full build does not accept a
  caller-selected work-directory base. A host-side step run directly uses
  `var/work` by default and leaves its work files there. In-chroot build steps
  use `/tmp` inside the builder.
