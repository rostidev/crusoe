# Prepare the builder chroot

This directory is for scripts that run inside the builder chroot at `var/chroot`. They will rebuild or extend the builder and install into its `/usr`. Scripts in `bootstrap/bootable/` build the separate target under `/mnt`.

## What this stage does

`bootstrap/build` creates the initial builder using the Crusoe cross-compiler. The planned in-chroot stage will rebuild those tools from source using the builder's own compiler and libraries, then add the extra tools needed to build the bootable target. The list and order will follow Crusoe's actual build dependencies; Python, Perl, and Texinfo are among the planned additions.

The initial tools remain available while their replacements are built. When this stage is complete, the builder will have rebuilt its toolset using programs from inside the chroot.

## Workflow

Build the initial builder on the Fedora host, then enter it:

```bash
./bootstrap/build
sudo ./bootstrap/enter-chroot /dev/vdb2
```

The planned entry point is `/bootstrap/inchroot/build`, but that script has not been written yet. After preparing the builder, run `/bootstrap/bootable/build` to start building the target under `/mnt`.

The source cache is available at `/bootstrap/sources`, and the shared version list is at `/bootstrap/versions`.

The builder's `/usr/bin/curl` uses wolfSSL for HTTPS. On entry, `enter-chroot` copies the host's DNS settings and CA bundle into the builder. The planned in-chroot scripts can then use curl to download sources without leaving the chroot. Save downloads in `/bootstrap/sources` so later builder and target builds can use them.

## After a full rebuild

Every run of `./bootstrap/build` recreates the initial builder and cross-compiler. Enter the new builder and repeat this preparation stage before building the target.
