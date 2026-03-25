#!/bin/sh
# install.sh — Install HA Monitor upstart service
# Run this once on the Kindle to enable auto-restart after suspend.
# Requires: mount -o rw,remount /

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BASE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
UPSTART_SRC="$BASE_DIR/config/ha-monitor.upstart"
UPSTART_DST="/etc/upstart/ha-monitor.conf"

# Check if root filesystem is writable
if ! touch /etc/.write-test 2>/dev/null; then
    printf 'ERROR: Root filesystem is read-only.\n' >&2
    printf 'Run: mount -o rw,remount /\n' >&2
    exit 1
fi
rm -f /etc/.write-test

# Install upstart config
if [ ! -f "$UPSTART_SRC" ]; then
    printf 'ERROR: Upstart config not found: %s\n' "$UPSTART_SRC" >&2
    exit 1
fi

cp "$UPSTART_SRC" "$UPSTART_DST"
chmod 644 "$UPSTART_DST"

printf 'Upstart service installed: %s\n' "$UPSTART_DST"
printf 'HA Monitor will auto-restart after suspend/reboot.\n'
printf 'Use start.sh/stop.sh to control the service.\n'
