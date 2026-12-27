#!/bin/sh
# Usage: sudo ./install.sh [PAD_ADDRESS]
# Without an address, the SZMY pad must be plugged in by USB.
set -eu
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "Run as root: sudo ./install.sh" >&2; exit 1; }

pad=${1:-}
if [ -z "$pad" ]; then
    for f in /sys/bus/hid/devices/0003:054C:0268.*/uevent; do
        [ -e "$f" ] && grep -q '^HID_NAME=SZMY-POWER' "$f" || continue
        pad=$(sed -n 's/^HID_UNIQ=//p' "$f")
    done
fi
pad=$(printf %s "$pad" | tr a-f A-F)
if ! printf '%s\n' "$pad" | grep -Eqx '([0-9A-F]{2}:){5}[0-9A-F]{2}'; then
    echo "No SZMY pad found by USB and no valid address given. Plug it in, or use:" >&2
    echo "  sudo ./install.sh AA:BB:CC:DD:EE:FF" >&2
    exit 1
fi

install -D -m 755 files/szmy-bt-wake /usr/local/sbin/szmy-bt-wake
install -D -m 644 files/szmy-bt-wake@.service /etc/systemd/system/szmy-bt-wake@.service
install -D -m 644 files/szmy-gamepad.conf /etc/systemd/system/bluetooth.service.d/szmy-gamepad.conf
install -D -m 644 files/90-szmy-ps3.rules /etc/udev/rules.d/90-szmy-ps3.rules
conf=/etc/szmy-bt-wake.conf
[ -e "$conf" ] || echo "# Bluetooth addresses of SZMY PS3 clones, one per line" > "$conf"
grep -qix "$pad" "$conf" || echo "$pad" >> "$conf"
systemctl daemon-reload
udevadm control --reload
echo "Installed for $pad."

for setting in UserspaceHID ClassicBondedOnly; do
    grep -Eq "^[[:space:]]*$setting[[:space:]]*=[[:space:]]*false" /etc/bluetooth/input.conf 2>/dev/null ||
        echo "STILL NEEDED: $setting=false in /etc/bluetooth/input.conf (see README, step 1)"
done
echo "Next: continue with step 3 in the README."
