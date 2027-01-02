#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin
export PATH

guard=/run/crusoe-power-button.shutdown

# Atomic owner-only creation suppresses duplicates while shutdown is pending.
if ! mkdir -m 0700 "$guard" 2>/dev/null; then
  if [ -e "$guard" ]; then
    exit 0
  fi
  echo "crusoe-power-button: cannot create $guard" >&2
  exit 1
fi

# Ask Dinit for an orderly rollback; do not bypass it with a direct reboot.
if ! /usr/sbin/poweroff; then
  echo "crusoe-power-button: poweroff failed" >&2
  if ! rmdir "$guard"; then
    echo "crusoe-power-button: cannot remove $guard" >&2
  fi
  exit 1
fi
