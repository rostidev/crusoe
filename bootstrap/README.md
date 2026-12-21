# Crusoe bootstrap

The bootstrap builds a temporary chroot for building software, then uses it to
assemble Crusoe's target root filesystem. The builder lives in `var/chroot`;
the target root is mounted at `/mnt` while target software is being installed.
The current target contains only the initial foundation and is not yet bootable.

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

The current test root partition is `/dev/vdb1`. Replace it with the root partition you intend to use:

```bash
sudo ./bootstrap/enter-chroot /dev/vdb1
```

To erase that partition and create a fresh ext4 filesystem labeled `CRUSOE_ROOT`, add `--format`:

```bash
sudo ./bootstrap/enter-chroot --format /dev/vdb1
```

Without `--format`, the existing filesystem is mounted as-is.

Inside the chroot, `/` is the builder environment from `var/chroot`. `enter-chroot` also mounts the target partition at `/mnt` and provides these paths:

| Path inside the chroot | What it provides | Setup |
| --- | --- | --- |
| `/dev`, `/proc`, `/sys` | Host device and kernel interfaces | Mounted by `enter-chroot` |
| `/run` | Runtime files for the chroot session | tmpfs mount |
| `/bootstrap/build` | In-chroot build entry point | Copied on entry |
| `/bootstrap/sources` | Cached source archives and patches | Bind mount of `var/cache` |
| `/bootstrap/fetch` | Shared download and verification helper | Copied on entry |
| `/bootstrap/versions` | Package versions and checksums | Bind mount of `bootstrap/versions` |
| `/bootstrap/inchroot` | Builder rebuild scripts | Bind mount of `bootstrap/inchroot` |
| `/bootstrap/bootable` | Target build scripts | Bind mount of `bootstrap/bootable` |
| `/mnt` | The target root filesystem | Selected partition mount |

On entry, `enter-chroot` copies the host's DNS settings to `/etc/resolv.conf` and its CA bundle to `/etc/ssl/cert.pem`. Curl uses these files to resolve download hosts and verify HTTPS certificates. These files, along with the copied `/bootstrap/build` and `/bootstrap/fetch`, remain in the builder after exit and are refreshed the next time you enter. The mounted paths in the table are unmounted when you exit.

## Build inside the chroot

When entering the chroot, `enter-chroot` copies the in-chroot build entry point to `/bootstrap/build` and the shared download helper to `/bootstrap/fetch`.

Run `/bootstrap/build` to rebuild the builder and then build the current target
foundation. Use `--inchroot` to rebuild only the builder, or `--bootable` to
build only the target foundation. The build order and components for each stage
are documented in [inchroot/README.md](inchroot/README.md) and
[bootable/README.md](bootable/README.md).

The builder and target use the same merged-`/usr` layout. The target README describes its paths and planned 32-bit and 64-bit library locations.

Tools installed in the builder do not automatically become part of the target. The builder's curl is available for in-chroot downloads; the target will need its own curl if it is to download sources after booting.

## Build environment

Host-side build scripts use `bootstrap/common` to set a controlled build environment. It clears inherited compiler and linker settings, `make` flags, `pkg-config` settings, library-search variables, and install-directory overrides such as `DESTDIR`.

This prevents settings from the shell that started the build from silently changing how packages are built or where they install.

Those scripts set an explicit `PATH`, with tools in `var/cross/bin` before the host's standard system directories. They do not set a process-wide `LD_LIBRARY_PATH`.

The bootstrap Binutils and GCC programs that run on Fedora and need Zstd are configured to find it in `var/cross/lib64` when they run. This avoids making unrelated host commands or Crusoe programs accidentally load the bootstrap Zstd library.

Package-specific settings are supplied by the relevant build script. In-chroot scripts use the builder's own tools and libraries.

The current disk layout and boot plan are described in `bootstrap/bootable/README.md`.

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
