#!/bin/bash

# Lets the panel set every one of the laptop's performance modes.
#
# The kernel offers five: low-power, quiet, balanced, balanced-performance,
# and performance. powerprofilesctl reaches three of them. The rest are set by
# writing to /sys/firmware/acpi/platform_profile, which only root may do, so
# this has systemd give the wheel group that at every boot, and now.
#
#   sudo tools/allow-all-modes.sh           allow it
#   sudo tools/allow-all-modes.sh --undo    take it back

set -euo pipefail

rule=/etc/tmpfiles.d/platform-profile.conf
file=/sys/firmware/acpi/platform_profile

(( EUID == 0 )) || {
  echo "allow-all-modes.sh: run this with sudo" >&2
  exit 1
}

if [[ ${1:-} == "--undo" ]]; then
  rm -f "$rule"
  chgrp root "$file"
  chmod 0644 "$file"
  echo "Only root may set the performance mode again."
  exit 0
fi

[[ -e $file ]] || {
  echo "allow-all-modes.sh: $file not found; this kernel offers no performance modes here" >&2
  exit 1
}

printf '# The Nitro panel sets the performance mode (omarchy-nitro).\nz %s 0664 root wheel - -\n' "$file" >"$rule"
systemd-tmpfiles --create "$rule"
echo "Members of the wheel group may now set the performance mode."
