#!/bin/sh
# Usage: sudo ./uninstall.sh
set -eu
[ "$(id -u)" = 0 ] || { echo "Run as root: sudo ./uninstall.sh" >&2; exit 1; }
rm -f /usr/local/sbin/szmy-bt-wake /etc/szmy-bt-wake.conf \
    /etc/systemd/system/szmy-bt-wake@.service \
    /etc/systemd/system/bluetooth.service.d/szmy-gamepad.conf \
    /etc/udev/rules.d/90-szmy-ps3.rules
rmdir /etc/systemd/system/bluetooth.service.d 2>/dev/null || true
systemctl daemon-reload
udevadm control --reload
echo "Removed. /etc/bluetooth/input.conf was not changed."
