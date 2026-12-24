#!/bin/sh
# Tests for setup-tex-shinobi.sh. The script is pointed at a fake /etc and /sys
# in a temporary directory, and sudo and the initramfs tools are stubbed, so
# nothing here touches the machine or needs the keyboard.
# Usage: ./test-setup-tex-shinobi.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/setup-tex-shinobi.sh"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/setup-tex-shinobi-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)

root="$tmp/root"
stubs="$tmp/stubs"
driver="$root/sys/bus/usb/drivers/usb-storage"

# sudo runs the command as the current user. Both initramfs tools are stubbed
# so the script takes that branch whichever distro the tests run on, and so the
# real ones are never reached.
mkdir -p "$stubs"
printf '#!/bin/sh\nexec "$@"\n' >"$stubs/sudo"
printf '#!/bin/sh\necho ran >"%s/initramfs"\n' "$tmp" >"$stubs/update-initramfs"
cp "$stubs/update-initramfs" "$stubs/dracut"
chmod +x "$stubs/sudo" "$stubs/update-initramfs" "$stubs/dracut"

# usb_device <bus-port> <vendor> <product>: a device with one interface bound
# to usb-storage, laid out as sysfs has it.
usb_device() {
  mkdir -p "$root/sys/bus/usb/devices/$1" "$driver/$1:1.3"
  echo "$2" >"$root/sys/bus/usb/devices/$1/idVendor"
  echo "$3" >"$root/sys/bus/usb/devices/$1/idProduct"
}

setup() {
  rm -rf "$root" "$tmp/initramfs" "$tmp/out" "$tmp/err"
  mkdir -p "$root/etc/modprobe.d" "$driver"
  : >"$driver/unbind"
}

# run: sets RC, leaves what the script said in $tmp/out and $tmp/err.
run() {
  PATH="$stubs:$PATH" SHINOBI_ROOT="$root" bash "$script" >"$tmp/out" 2>"$tmp/err"
  RC=$?
}

fails=0
run_case() {
  setup
  if "$1"; then
    echo "ok   $1"
  else
    echo "FAIL: $1"
    fails=$((fails + 1))
  fi
}

# ── Cases ─────────────────────────────────────────────────────────
a_keyboard_plugged_in_now_is_unbound() {
  usb_device 3-1.2.2 04d9 0407
  run
  [ "$RC" -eq 0 ] || return 1
  [ "$(cat "$driver/unbind")" = "3-1.2.2:1.3" ]
}

another_usb_disk_is_left_bound() {
  usb_device 2-1 0781 5581
  run
  [ "$RC" -eq 0 ] || return 1
  [ ! -s "$driver/unbind" ]
}

only_the_keyboard_is_unbound_when_a_real_disk_is_plugged_in_too() {
  usb_device 2-1 0781 5581
  usb_device 3-1.2.2 04d9 0407
  run
  [ "$RC" -eq 0 ] || return 1
  [ "$(cat "$driver/unbind")" = "3-1.2.2:1.3" ]
}

no_keyboard_plugged_in_is_not_an_error() {
  run
  [ "$RC" -eq 0 ] || return 1
  [ ! -s "$driver/unbind" ]
}

usb_storage_not_loaded_is_not_an_error() {
  rm -rf "$root/sys"
  run
  [ "$RC" -eq 0 ]
}

# The write is refused by making unbind a directory, which fails for root too.
a_failed_unbind_is_reported_and_fails_the_run() {
  usb_device 3-1.2.2 04d9 0407
  rm -f "$driver/unbind"
  mkdir "$driver/unbind"
  run
  [ "$RC" -ne 0 ] || return 1
  grep -q '3-1\.2\.2:1\.3' "$tmp/err"
}

# The modprobe.d file and the initramfs are what make the fix hold after a
# replug or a reboot, so a keyboard that will not unbind must not stop them.
a_failed_unbind_still_leaves_the_lasting_fix_in_place() {
  usb_device 3-1.2.2 04d9 0407
  rm -f "$driver/unbind"
  mkdir "$driver/unbind"
  run
  grep -q '^options usb-storage quirks=04d9:0407:i$' \
    "$root/etc/modprobe.d/tex-shinobi-keyboard.conf" || return 1
  [ -e "$tmp/initramfs" ]
}

for c in \
  a_keyboard_plugged_in_now_is_unbound \
  another_usb_disk_is_left_bound \
  only_the_keyboard_is_unbound_when_a_real_disk_is_plugged_in_too \
  no_keyboard_plugged_in_is_not_an_error \
  usb_storage_not_loaded_is_not_an_error \
  a_failed_unbind_is_reported_and_fails_the_run \
  a_failed_unbind_still_leaves_the_lasting_fix_in_place; do
  run_case "$c"
done

[ "$fails" -eq 0 ]
