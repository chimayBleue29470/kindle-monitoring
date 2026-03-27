#!/bin/sh
# ha-monitor.sh — Main HA Monitor daemon
# Presence-driven state machine for e-ink dashboard display.
#
# States:
#   sleep  — No presence. Poll every SLEEP_CHECK_INTERVAL_MINUTES.
#   active — Presence detected. Refresh dashboard every ACTIVE_REFRESH_INTERVAL_MINUTES.
#   grace  — Presence just lost. Keep polling for GRACE_PERIOD_MINUTES before sleeping.
#
# This script is launched by start.sh and should not be called directly.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Source libraries
. "$SCRIPT_DIR/ha-utils.sh"
. "$SCRIPT_DIR/ha-api.sh"

# --- Initialization ---

load_config || exit 1

mkdir -p "$VAR_DIR"
write_pid
read_state

# Signal handling for clean shutdown
_shutdown=0
trap '_shutdown=1' INT TERM HUP

log_msg "INFO" "Daemon started (state: $current_state)"
prevent_screensaver
disable_overlays

# --- Helper functions ---

# Perform a full refresh cycle: download image + display
do_refresh() {
    if battery_skip_image; then
        log_msg "INFO" "Skipping image download (low battery)"
        return 0
    fi

    if download_dashboard; then
        disable_overlays
        display_image "$DASHBOARD_FILE"
        last_image_epoch=$(date +%s)
        return 0
    fi

    # Download failed: keep displaying stale image if available
    if [ -f "$DASHBOARD_FILE" ]; then
        log_msg "WARN" "Using stale dashboard image"
    fi
    return 1
}

# Connect WiFi, run callback, disconnect WiFi (unless KEEP_WIFI=1)
# Usage: with_wifi callback_function
with_wifi() {
    wifi_enable
    if ! wifi_wait_connected; then
        log_msg "WARN" "WiFi connection failed, skipping cycle"
        if [ "${KEEP_WIFI:-0}" -ne 1 ]; then
            wifi_disable
        fi
        return 1
    fi
    "$@"
    _rc=$?
    if [ "${KEEP_WIFI:-0}" -ne 1 ]; then
        wifi_disable
    else
        log_msg "DEBUG" "KEEP_WIFI=1, WiFi stays active"
    fi
    return "$_rc"
}

# --- State handlers ---

handle_sleep() {
    check_presence
    _presence=$?

    if [ "$_presence" -eq 0 ]; then
        # Presence detected: transition to active
        log_msg "INFO" "Presence detected, activating"
        do_refresh
        current_state="$STATE_ACTIVE"
        write_state "$STATE_ACTIVE" 0 "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$ACTIVE_REFRESH_INTERVAL_MINUTES")
    elif [ "$_presence" -eq 2 ]; then
        # Error: stay in sleep, retry next cycle
        log_msg "WARN" "Presence check error, staying in sleep"
        _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
    else
        # No presence: stay in sleep
        _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
    fi
}

handle_active() {
    check_presence
    _presence=$?

    if [ "$_presence" -eq 0 ]; then
        # Still present: refresh dashboard
        do_refresh
        write_state "$STATE_ACTIVE" 0 "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$ACTIVE_REFRESH_INTERVAL_MINUTES")
    elif [ "$_presence" -eq 1 ]; then
        # Presence lost: enter grace period
        log_msg "INFO" "Presence lost, entering grace period"
        grace_start_epoch=$(date +%s)
        current_state="$STATE_GRACE"
        do_refresh
        write_state "$STATE_GRACE" "$grace_start_epoch" "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
    else
        # Error: stay active, retry next cycle
        log_msg "WARN" "Presence check error, staying active"
        _next_interval=$(battery_adjusted_interval "$ACTIVE_REFRESH_INTERVAL_MINUTES")
    fi
}

handle_grace() {
    _now=$(date +%s)
    _grace_seconds=$(( GRACE_PERIOD_MINUTES * 60 ))
    _elapsed=$(( _now - grace_start_epoch ))

    check_presence
    _presence=$?

    if [ "$_presence" -eq 0 ]; then
        # Presence returned: back to active
        log_msg "INFO" "Presence returned during grace, reactivating"
        current_state="$STATE_ACTIVE"
        do_refresh
        write_state "$STATE_ACTIVE" 0 "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$ACTIVE_REFRESH_INTERVAL_MINUTES")
    elif [ "$_elapsed" -ge "$_grace_seconds" ]; then
        # Grace period expired: go to sleep
        log_msg "INFO" "Grace period expired, entering sleep"
        current_state="$STATE_SLEEP"
        write_state "$STATE_SLEEP" 0 "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
    else
        # Still in grace: keep refreshing, poll at sleep interval
        do_refresh
        write_state "$STATE_GRACE" "$grace_start_epoch" "$last_image_epoch"

        _remaining=$(( _grace_seconds - _elapsed ))
        _sleep_seconds=$(( SLEEP_CHECK_INTERVAL_MINUTES * 60 ))
        if [ "$_remaining" -lt "$_sleep_seconds" ]; then
            # Wake up exactly when grace expires
            _next_interval=$(( (_remaining + 59) / 60 ))  # Round up to minutes
            [ "$_next_interval" -lt 1 ] && _next_interval=1
        else
            _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
        fi
    fi
}

# --- Main loop ---

while [ "$_shutdown" -eq 0 ]; do
    _next_interval="$SLEEP_CHECK_INTERVAL_MINUTES"

    # Run the appropriate state handler with WiFi
    with_wifi "handle_${current_state}"

    # Check for shutdown signal between cycles
    if [ "$_shutdown" -ne 0 ]; then
        break
    fi

    # Schedule RTC wakeup and sleep
    suspend_and_wake "$_next_interval"
done

# --- Shutdown ---

cleanup
log_msg "INFO" "Daemon exited"
