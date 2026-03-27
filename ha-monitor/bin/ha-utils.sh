#!/bin/sh
# ha-utils.sh — Shared utility functions for HA Monitor
# Sourced by other scripts. Do not execute directly.
#
# Provides: logging, WiFi control, e-ink display, power management,
#           state persistence, battery monitoring, and cleanup.

# shellcheck disable=SC2034  # Variables used by sourcing scripts

# --- Paths ---

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BASE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VAR_DIR="$BASE_DIR/var"
CONFIG_FILE="$BASE_DIR/config/ha-monitor.conf"
PID_FILE="$VAR_DIR/ha-monitor.pid"
LOG_FILE="$VAR_DIR/ha-monitor.log"
STATE_FILE="$VAR_DIR/state"
DASHBOARD_FILE="$VAR_DIR/dashboard.png"

# --- State constants ---

STATE_SLEEP="sleep"
STATE_ACTIVE="active"
STATE_GRACE="grace"

# --- Logging ---

# Log levels: DEBUG=0, INFO=1, WARN=2, ERROR=3
_log_level_num() {
    case "$1" in
        DEBUG) printf '0' ;;
        INFO)  printf '1' ;;
        WARN)  printf '2' ;;
        ERROR) printf '3' ;;
        *)     printf '1' ;;
    esac
}

log_msg() {
    _level="$1"
    shift
    _msg="$*"

    _configured_num=$(_log_level_num "${LOG_LEVEL:-INFO}")
    _current_num=$(_log_level_num "$_level")

    if [ "$_current_num" -ge "$_configured_num" ]; then
        _timestamp=$(date '+%Y-%m-%d %H:%M:%S')
        printf '%s [%s] %s\n' "$_timestamp" "$_level" "$_msg" >> "$LOG_FILE"
    fi

    _rotate_log
}

_rotate_log() {
    if [ ! -f "$LOG_FILE" ]; then
        return
    fi

    _max_bytes=$(( ${LOG_MAX_SIZE_KB:-512} * 1024 ))
    _size=$(wc -c < "$LOG_FILE" 2>/dev/null) || _size=0
    # Arithmetic context handles leading whitespace from wc

    if [ "$_size" -gt "$_max_bytes" ]; then
        mv "$LOG_FILE" "$LOG_FILE.old"
        # Write directly to avoid recursion through log_msg -> _rotate_log
        _timestamp=$(date '+%Y-%m-%d %H:%M:%S')
        printf '%s [%s] %s\n' "$_timestamp" "INFO" "Log rotated" >> "$LOG_FILE"
    fi
}

# --- Configuration ---

load_config() {
    if [ ! -f "$CONFIG_FILE" ]; then
        printf 'ERROR: Config file not found: %s\n' "$CONFIG_FILE" >&2
        printf 'Copy the example config and fill in your values:\n' >&2
        printf '  cp %s/config/ha-monitor.conf.example %s\n' "$BASE_DIR" "$CONFIG_FILE" >&2
        return 1
    fi

    # shellcheck source=/dev/null
    . "$CONFIG_FILE"

    # Validate required fields
    if [ -z "$HA_URL" ]; then
        printf 'ERROR: HA_URL is not set in %s\n' "$CONFIG_FILE" >&2
        return 1
    fi
    if [ -z "$HA_TOKEN" ]; then
        printf 'ERROR: HA_TOKEN is not set in %s\n' "$CONFIG_FILE" >&2
        return 1
    fi
    if [ -z "$PRESENCE_ENTITY" ]; then
        printf 'ERROR: PRESENCE_ENTITY is not set in %s\n' "$CONFIG_FILE" >&2
        return 1
    fi
    if [ -z "$IMAGE_URL" ]; then
        printf 'ERROR: IMAGE_URL is not set in %s\n' "$CONFIG_FILE" >&2
        return 1
    fi

    # Apply defaults for optional fields
    PRESENCE_STATE="${PRESENCE_STATE:-on}"
    SLEEP_CHECK_INTERVAL_MINUTES="${SLEEP_CHECK_INTERVAL_MINUTES:-5}"
    ACTIVE_REFRESH_INTERVAL_MINUTES="${ACTIVE_REFRESH_INTERVAL_MINUTES:-60}"
    GRACE_PERIOD_MINUTES="${GRACE_PERIOD_MINUTES:-15}"
    DEVICE_NAME="${DEVICE_NAME:-kindle}"
    WIFI_CONNECT_TIMEOUT_SECONDS="${WIFI_CONNECT_TIMEOUT_SECONDS:-30}"
    HTTP_TIMEOUT_SECONDS="${HTTP_TIMEOUT_SECONDS:-15}"
    FULL_REFRESH_INTERVAL="${FULL_REFRESH_INTERVAL:-6}"
    KEEP_WIFI="${KEEP_WIFI:-0}"
    LOG_LEVEL="${LOG_LEVEL:-INFO}"
    LOG_MAX_SIZE_KB="${LOG_MAX_SIZE_KB:-512}"

    return 0
}

check_config_permissions() {
    if [ ! -f "$CONFIG_FILE" ]; then
        return
    fi

    # Try GNU stat, then BusyBox stat, then skip
    _perms=$(stat -c '%a' "$CONFIG_FILE" 2>/dev/null) || \
    _perms=$(stat -f '%Lp' "$CONFIG_FILE" 2>/dev/null) || \
    return 0

    case "$_perms" in
        600|400) ;;
        *)
            log_msg "WARN" "Config file is readable by others (mode $_perms). Run: chmod 600 $CONFIG_FILE"
            ;;
    esac
}

# --- WiFi ---

wifi_enable() {
    lipc-set-prop com.lab126.cmd wirelessEnable 1 2>/dev/null
    log_msg "DEBUG" "WiFi enable requested"
}

wifi_disable() {
    lipc-set-prop com.lab126.cmd wirelessEnable 0 2>/dev/null
    log_msg "DEBUG" "WiFi disabled"
}

wifi_wait_connected() {
    _timeout="${WIFI_CONNECT_TIMEOUT_SECONDS:-30}"
    _elapsed=0

    while [ "$_elapsed" -lt "$_timeout" ]; do
        _state=$(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)
        if [ "$_state" = "CONNECTED" ]; then
            log_msg "DEBUG" "WiFi connected"
            return 0
        fi
        sleep 1
        _elapsed=$(( _elapsed + 1 ))
    done

    log_msg "WARN" "WiFi connection timeout after ${_timeout}s"
    return 1
}

# --- Display ---

# Track partial refresh count for full refresh scheduling.
# Initialised to FULL_REFRESH_INTERVAL-1 so the first display after daemon
# start always triggers a full refresh, clearing any Kindle UI ghosting.
_refresh_count=$(( ${FULL_REFRESH_INTERVAL:-6} - 1 ))

display_image() {
    _image="$1"

    if [ ! -f "$_image" ]; then
        log_msg "ERROR" "Image file not found: $_image"
        return 1
    fi

    _refresh_count=$(( _refresh_count + 1 ))

    if [ "$(( _refresh_count % ${FULL_REFRESH_INTERVAL:-6} ))" -eq 0 ]; then
        eips -f -g "$_image" 2>/dev/null
        log_msg "DEBUG" "Full e-ink refresh (#$_refresh_count)"
    else
        eips -g "$_image" 2>/dev/null
        log_msg "DEBUG" "Partial e-ink refresh (#$_refresh_count)"
    fi
}

display_text() {
    _row="${1:-0}"
    _col="${2:-0}"
    _text="$3"
    eips "$_col" "$_row" "$_text" 2>/dev/null
}

# --- Power management ---

# Suspend the device for _minutes using direct kernel suspend-to-RAM.
#
# Mechanism:
#   1. WiFi off + sleep 3s — the wireless driver blocks suspend with EBUSY;
#      it needs a few seconds to fully release its PM locks after the disable
#      command is sent. powerd stays running throughout (manages button wake).
#   2. Set /sys/class/rtc/rtc0/wakealarm (absolute epoch)
#   3. echo mem > /sys/power/state — write() blocks in the kernel until the
#      RTC fires or the user presses the button; the process is kernel-frozen
#      (not SIGSTOP'd) and resumes automatically without manual interaction
#
# Args: $1 = interval in minutes
suspend_and_wake() {
    _minutes="$1"
    _seconds=$(( _minutes * 60 ))

    lipc-set-prop -i com.lab126.powerd preventScreenSaver 0 2>/dev/null
    disable_overlays

    log_msg "DEBUG" "Suspending for ${_minutes}min"

    # Disable WiFi and wait for the driver to fully release its PM locks.
    # Sending the disable command is not enough — the driver needs a few
    # seconds to complete shutdown, otherwise echo mem returns EBUSY.
    wifi_disable
    sleep 5

    # Re-hide overlays: wifi_disable triggers the system airplane mode icon
    # which may reload the status bar blanket module. Calling disable_overlays
    # again ensures the e-ink freezes on a clean dashboard image.
    disable_overlays

    # Re-display the dashboard to ensure a clean image is frozen on the e-ink.
    # During the wifi_disable + sleep 5 window, the Kindle screensaver may draw
    # over our dashboard. Refreshing here guarantees the last e-ink write is ours.
    if [ -f "$DASHBOARD_FILE" ]; then
        eips -g "$DASHBOARD_FILE" 2>/dev/null
    fi

    # Program RTC wakeup alarm (absolute epoch)
    _waketime=$(( $(date +%s) + _seconds ))
    echo 0 > /sys/class/rtc/rtc0/wakealarm 2>/dev/null
    if echo "$_waketime" > /sys/class/rtc/rtc0/wakealarm 2>/dev/null; then
        log_msg "DEBUG" "RTC alarm set for ${_minutes}min, entering mem suspend"
    else
        log_msg "WARN" "RTC alarm write failed, device may not wake automatically"
    fi

    # Suspend to RAM — write() blocks until RTC fires or button press.
    # Retry up to 3 times with 5s delay to handle transient EBUSY from
    # periodic Kindle system tasks (OTA check, cloud sync).
    sync
    _attempt=0
    _suspended=0
    while [ "$_attempt" -lt 3 ] && [ "$_suspended" -eq 0 ]; do
        _attempt=$(( _attempt + 1 ))
        if echo mem > /sys/power/state 2>/dev/null; then
            _suspended=1
        else
            log_msg "WARN" "Suspend attempt ${_attempt}/3 failed (EBUSY), retrying in 5s"
            sleep 5
        fi
    done
    if [ "$_suspended" -eq 0 ]; then
        log_msg "WARN" "Suspend failed after 3 attempts, falling back to timed sleep"
        sleep "$_seconds"
    fi

    log_msg "DEBUG" "Woke up from suspend (state: $current_state)"

    # Restore WiFi if debug mode requires it
    if [ "${KEEP_WIFI:-0}" -eq 1 ]; then
        wifi_enable
    fi

    prevent_screensaver
    disable_overlays
}

prevent_screensaver() {
    lipc-set-prop -i com.lab126.powerd preventScreenSaver 1 2>/dev/null
}

restore_screensaver() {
    lipc-set-prop -i com.lab126.powerd preventScreenSaver 0 2>/dev/null
}

disable_overlays() {
    lipc-set-prop com.lab126.blanket unload screen_saver 2>/dev/null
    lipc-set-prop com.lab126.blanket unload status_bar 2>/dev/null
    log_msg "DEBUG" "System overlays disabled"
}

restore_overlays() {
    lipc-set-prop com.lab126.blanket load screen_saver 2>/dev/null
    lipc-set-prop com.lab126.blanket load status_bar 2>/dev/null
    log_msg "DEBUG" "System overlays restored"
}

# --- Battery ---

battery_level() {
    _bat=$(lipc-get-prop com.lab126.powerd battLevel 2>/dev/null) || _bat=0
    # Ensure numeric output for arithmetic callers
    case "$_bat" in
        ''|*[!0-9]*) printf '0' ;;
        *) printf '%s' "$_bat" ;;
    esac
}

battery_is_charging() {
    _status=$(lipc-get-prop com.lab126.powerd isCharging 2>/dev/null)
    [ "$_status" = "1" ]
}

# Adjust interval based on battery level to prevent drain
battery_adjusted_interval() {
    _base_interval="$1"
    _level=$(battery_level)

    if [ "$_level" -le 5 ]; then
        printf '%s' "$(( _base_interval * 6 ))"
        log_msg "WARN" "Battery critical (${_level}%), interval x6"
    elif [ "$_level" -le 10 ]; then
        printf '%s' "$(( _base_interval * 3 ))"
        log_msg "WARN" "Battery low (${_level}%), interval x3"
    else
        printf '%s' "$_base_interval"
    fi
}

battery_skip_image() {
    _level=$(battery_level)
    [ "$_level" -le 10 ]
}

# --- State persistence ---

read_state() {
    current_state="$STATE_SLEEP"
    grace_start_epoch=0
    last_image_epoch=0

    if [ ! -f "$STATE_FILE" ]; then
        return
    fi

    # Parse state file without sourcing to avoid code injection risk.
    # The file is written by write_state() with controlled values, but
    # manual parsing is safer against filesystem tampering.
    _raw_state=$(grep '^current_state=' "$STATE_FILE" | head -1 | sed 's/^current_state="//;s/"$//')
    _raw_grace=$(grep '^grace_start_epoch=' "$STATE_FILE" | head -1 | sed 's/^grace_start_epoch=//')
    _raw_image=$(grep '^last_image_epoch=' "$STATE_FILE" | head -1 | sed 's/^last_image_epoch=//')

    # Validate state value against known constants
    case "$_raw_state" in
        "$STATE_SLEEP"|"$STATE_ACTIVE"|"$STATE_GRACE")
            current_state="$_raw_state" ;;
        *)
            current_state="$STATE_SLEEP" ;;
    esac

    # Validate epoch values are non-negative integers
    case "$_raw_grace" in
        ''|*[!0-9]*) grace_start_epoch=0 ;;
        *) grace_start_epoch="$_raw_grace" ;;
    esac

    case "$_raw_image" in
        ''|*[!0-9]*) last_image_epoch=0 ;;
        *) last_image_epoch="$_raw_image" ;;
    esac
}

write_state() {
    _state="$1"
    _grace_start="${2:-${grace_start_epoch:-0}}"
    _last_image="${3:-${last_image_epoch:-0}}"

    printf 'current_state="%s"\ngrace_start_epoch=%s\nlast_image_epoch=%s\n' \
        "$_state" "$_grace_start" "$_last_image" > "$STATE_FILE"
}

# --- PID management ---

write_pid() {
    printf '%s' "$$" > "$PID_FILE"
}

read_pid() {
    if [ -f "$PID_FILE" ]; then
        cat "$PID_FILE"
    fi
}

is_running() {
    _pid=$(read_pid)
    if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
        return 0
    fi
    return 1
}

# --- Cleanup ---

cleanup() {
    log_msg "INFO" "Shutting down"
    restore_screensaver
    restore_overlays
    if [ "${KEEP_WIFI:-0}" -ne 1 ]; then
        wifi_disable
    fi
    rm -f "$PID_FILE"
    log_msg "INFO" "Cleanup complete"
}
