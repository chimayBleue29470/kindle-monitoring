#!/bin/bash
# mock-commands.sh — Mock Kindle system commands for testing
# Sourced by test scripts to override lipc-*, eips, wget, etc.
#
# Test scripts control mock behavior by setting MOCK_* variables.

# --- Mock state ---
MOCK_BATTERY_LEVEL="${MOCK_BATTERY_LEVEL:-85}"
MOCK_IS_CHARGING="${MOCK_IS_CHARGING:-0}"
MOCK_WIFI_STATE="${MOCK_WIFI_STATE:-CONNECTED}"
MOCK_WIFI_ENABLED=0
MOCK_SCREENSAVER_PREVENTED=0
MOCK_SUSPEND_COUNT=0
MOCK_RTC_WAKEUP_MINUTES=0
MOCK_EIPS_CALLS=0
MOCK_EIPS_LAST_IMAGE=""

# --- lipc-get-prop mock ---
lipc-get-prop() {
    _component="$1"
    _prop="$2"

    case "${_component}.${_prop}" in
        com.lab126.powerd.battLevel)
            printf '%s' "$MOCK_BATTERY_LEVEL"
            ;;
        com.lab126.powerd.isCharging)
            printf '%s' "$MOCK_IS_CHARGING"
            ;;
        com.lab126.wifid.cmState)
            printf '%s' "$MOCK_WIFI_STATE"
            ;;
        *)
            printf 'mock: unknown prop %s.%s\n' "$_component" "$_prop" >&2
            return 1
            ;;
    esac
}

# --- lipc-set-prop mock ---
lipc-set-prop() {
    _flags=""
    while [ "${1#-}" != "$1" ]; do
        _flags="$_flags $1"
        shift
    done

    _component="$1"
    _prop="$2"
    _value="$3"

    case "${_component}.${_prop}" in
        com.lab126.cmd.wirelessEnable)
            if [ "$_value" = "1" ]; then
                MOCK_WIFI_ENABLED=1
            else
                MOCK_WIFI_ENABLED=0
            fi
            ;;
        com.lab126.powerd.preventScreenSaver)
            MOCK_SCREENSAVER_PREVENTED="$_value"
            ;;
        com.lab126.powerd.rtcWakeup)
            MOCK_RTC_WAKEUP_MINUTES=$(( _value / 60 ))
            ;;
    esac
}

# --- eips mock ---
eips() {
    MOCK_EIPS_CALLS=$(( MOCK_EIPS_CALLS + 1 ))

    # Detect image display calls (-g or -f -g)
    while [ $# -gt 0 ]; do
        case "$1" in
            -g)
                shift
                MOCK_EIPS_LAST_IMAGE="$1"
                ;;
        esac
        shift
    done
}

# --- wget mock ---
# Controlled by MOCK_WGET_PRESENCE_RESPONSE and MOCK_WGET_IMAGE_RESULT
wget() {
    _output_file=""
    _url=""

    # Parse args to find -O and URL
    while [ $# -gt 0 ]; do
        case "$1" in
            -O)
                shift
                _output_file="$1"
                ;;
            -q|-T|--header=*|--header)
                # Skip flags and their values
                case "$1" in
                    -T|--header) shift ;;
                esac
                ;;
            http*|/*)
                _url="$1"
                ;;
        esac
        shift
    done

    # Determine response based on URL pattern
    case "$_url" in
        */api/states/*)
            # Presence check
            if [ "${MOCK_WGET_FAIL:-0}" = "1" ]; then
                return 1
            fi
            printf '%s' "${MOCK_WGET_PRESENCE_RESPONSE:-"{\"state\":\"off\"}"}" > "$_output_file"
            ;;
        *)
            # Dashboard image download
            if [ "${MOCK_WGET_FAIL:-0}" = "1" ]; then
                return 1
            fi
            if [ "${MOCK_WGET_IMAGE_FAIL:-0}" = "1" ]; then
                return 1
            fi
            # Write a small placeholder file
            printf 'FAKE_PNG_DATA' > "$_output_file"
            ;;
    esac
}

# --- lipc-wait-event mock ---
lipc-wait-event() {
    # Immediately return success (simulates instant readyToSuspend/wakeUp)
    return 0
}

# --- sleep mock ---
# Override sleep to avoid real delays in tests (e.g., wifi_wait_connected loop)
sleep() {
    MOCK_SLEEP_CALLS=$(( ${MOCK_SLEEP_CALLS:-0} + 1 ))
    MOCK_SLEEP_LAST="$1"
    return 0
}

# --- Power management mocks ---

# Override suspend_and_wake to just count calls and capture interval (don't actually suspend!)
suspend_and_wake() {
    MOCK_SUSPEND_COUNT=$(( MOCK_SUSPEND_COUNT + 1 ))
    MOCK_RTC_WAKEUP_MINUTES="$1"
}
