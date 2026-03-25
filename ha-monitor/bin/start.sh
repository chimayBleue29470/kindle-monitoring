#!/bin/sh
# start.sh — Start the HA Monitor daemon
# Called by KUAL menu or manually via SSH.
# Uses upstart if installed, otherwise falls back to background process.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Source utilities
. "$SCRIPT_DIR/ha-utils.sh"

# Ensure var directory exists
mkdir -p "$VAR_DIR"

# Check if already running
if is_running; then
    _pid=$(read_pid)
    printf 'HA Monitor is already running (PID %s)\n' "$_pid" >&2
    exit 1
fi

# Load and validate configuration
if ! load_config; then
    printf 'ERROR: Invalid config. Check ha-monitor.conf\n' >&2
    exit 1
fi

# Warn about config file permissions
check_config_permissions

log_msg "INFO" "Starting HA Monitor (device: $DEVICE_NAME)"

# Use upstart if installed, otherwise fallback to direct launch
if [ -f /etc/upstart/ha-monitor.conf ]; then
    start ha-monitor 2>/dev/null
    sleep 1
    if status ha-monitor 2>/dev/null | grep -q "running"; then
        log_msg "INFO" "Daemon started via upstart"
        printf 'HA Monitor started (upstart)\n'
    else
        log_msg "ERROR" "Upstart failed to start daemon"
        printf 'ERROR: Failed to start via upstart\n' >&2
        exit 1
    fi
else
    # Fallback: launch daemon in background
    "$SCRIPT_DIR/ha-monitor.sh" &
    _daemon_pid=$!

    sleep 1
    if kill -0 "$_daemon_pid" 2>/dev/null; then
        log_msg "INFO" "Daemon started (PID $_daemon_pid)"
        printf 'HA Monitor started (PID %s)\n' "$_daemon_pid"
    else
        log_msg "ERROR" "Daemon failed to start"
        printf 'ERROR: Daemon failed to start\n' >&2
        exit 1
    fi
fi
