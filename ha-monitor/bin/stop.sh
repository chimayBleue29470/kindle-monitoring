#!/bin/sh
# stop.sh — Stop the HA Monitor daemon
# Called by KUAL menu or manually via SSH.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Source utilities
. "$SCRIPT_DIR/ha-utils.sh"

# Load config to respect KEEP_WIFI setting
load_config 2>/dev/null

# Stop via upstart if installed
if [ -f /etc/upstart/ha-monitor.conf ]; then
    if stop ha-monitor 2>/dev/null; then
        log_msg "INFO" "HA Monitor stopped via upstart"
        rm -f "$PID_FILE"
        restore_screensaver
        restore_overlays
        if [ "${KEEP_WIFI:-0}" -ne 1 ]; then
            wifi_disable
        fi
        printf 'HA Monitor stopped (upstart)\n'
        exit 0
    fi
fi

if ! is_running; then
    printf 'HA Monitor is not running\n' >&2
    rm -f "$PID_FILE"
    exit 0
fi

_pid=$(read_pid)
log_msg "INFO" "Stopping daemon (PID $_pid)"

kill "$_pid" 2>/dev/null

# Wait for graceful shutdown (max 5 seconds)
_wait=0
while [ "$_wait" -lt 5 ] && kill -0 "$_pid" 2>/dev/null; do
    sleep 1
    _wait=$(( _wait + 1 ))
done

# Force kill if still running
if kill -0 "$_pid" 2>/dev/null; then
    log_msg "WARN" "Daemon did not stop gracefully, sending SIGKILL"
    kill -9 "$_pid" 2>/dev/null
fi

rm -f "$PID_FILE"
restore_screensaver
restore_overlays

if [ "${KEEP_WIFI:-0}" -ne 1 ]; then
    wifi_disable
fi

log_msg "INFO" "HA Monitor stopped"
printf 'HA Monitor stopped\n'
