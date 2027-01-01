#!/bin/sh
set -eu

if [ "$#" -ne 1 ] || [ "$1" != start ]; then
  echo "early-filesystems: expected the start action" >&2
  exit 2
fi

PATH=/usr/bin:/usr/sbin:/bin:/sbin
export PATH

mount_if_needed() {
  target="$1"
  shift

  if ! mountpoint -q "$target"; then
    mount -n "$@" "$target"
  fi
}

mount_if_needed /sys -t sysfs sysfs
mount_if_needed /dev -t devtmpfs devtmpfs

mkdir -p /dev/pts /dev/shm
mount_if_needed /dev/shm -t tmpfs -o mode=1777,nosuid,nodev tmpfs
mount_if_needed /dev/pts -t devpts -o gid=5,mode=0620,ptmxmode=0666 devpts
mount_if_needed /run -t tmpfs -o mode=0755,nosuid,nodev tmpfs
mount_if_needed /proc -t proc proc

mkdir -p /run/lock /run/udev
chmod 1777 /run/lock
mkdir -p /run/faillock
chown root:root /run/faillock
chmod 0755 /run/faillock

if [ ! -e /run/utmp ]; then
  install -m 0664 -o root -g utmp /dev/null /run/utmp
fi
chown root:utmp /run/utmp
chmod 0664 /run/utmp
