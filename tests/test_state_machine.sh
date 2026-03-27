#!/bin/bash
# test_state_machine.sh — Tests for the state machine logic in ha-monitor.sh
#
# Tests the state transition handlers without running the main loop.

# Setup
. "$TESTS_DIR/mocks/mock-commands.sh"
. "$PROJECT_DIR/ha-monitor/bin/ha-utils.sh"
. "$PROJECT_DIR/ha-monitor/bin/ha-api.sh"

# Override paths
VAR_DIR=$(mktemp -d)
LOG_FILE="$VAR_DIR/ha-monitor.log"
STATE_FILE="$VAR_DIR/state"
DASHBOARD_FILE="$VAR_DIR/dashboard.png"
LOG_LEVEL="WARN"

# Set config
HA_URL="http://test.local:8123"
HA_TOKEN="test-token"
PRESENCE_ENTITY="sensor.test_presence"
PRESENCE_STATE="home"
IMAGE_URL="http://test.local:8123/local/dashboard.png"
HTTP_TIMEOUT_SECONDS=5
SLEEP_CHECK_INTERVAL_MINUTES=5
ACTIVE_REFRESH_INTERVAL_MINUTES=30
GRACE_PERIOD_MINUTES=15
MOCK_BATTERY_LEVEL=85
MOCK_WGET_FAIL=0

# Source the daemon to get handler functions (but not the main loop)
# We need to extract the handler functions. Source them inline:

# --- Replicate handler functions from ha-monitor.sh ---

do_refresh() {
    if battery_skip_image; then
        return 0
    fi
    if download_dashboard; then
        display_image "$DASHBOARD_FILE"
        last_image_epoch=$(date +%s)
        return 0
    fi
    return 1
}

_next_interval=""

handle_sleep() {
    check_presence
    _presence=$?
    if [ "$_presence" -eq 0 ]; then
        do_refresh
        current_state="$STATE_ACTIVE"
        write_state "$STATE_ACTIVE" 0 "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$ACTIVE_REFRESH_INTERVAL_MINUTES")
    elif [ "$_presence" -eq 2 ]; then
        _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
    else
        _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
    fi
}

handle_active() {
    check_presence
    _presence=$?
    if [ "$_presence" -eq 0 ]; then
        do_refresh
        write_state "$STATE_ACTIVE" 0 "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$ACTIVE_REFRESH_INTERVAL_MINUTES")
    elif [ "$_presence" -eq 1 ]; then
        grace_start_epoch=$(date +%s)
        current_state="$STATE_GRACE"
        do_refresh
        write_state "$STATE_GRACE" "$grace_start_epoch" "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
    else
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
        current_state="$STATE_ACTIVE"
        do_refresh
        write_state "$STATE_ACTIVE" 0 "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$ACTIVE_REFRESH_INTERVAL_MINUTES")
    elif [ "$_elapsed" -ge "$_grace_seconds" ]; then
        current_state="$STATE_SLEEP"
        write_state "$STATE_SLEEP" 0 "$last_image_epoch"
        _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
    else
        do_refresh
        write_state "$STATE_GRACE" "$grace_start_epoch" "$last_image_epoch"
        _remaining=$(( _grace_seconds - _elapsed ))
        _sleep_seconds=$(( SLEEP_CHECK_INTERVAL_MINUTES * 60 ))
        if [ "$_remaining" -lt "$_sleep_seconds" ]; then
            _next_interval=$(( (_remaining + 59) / 60 ))
            [ "$_next_interval" -lt 1 ] && _next_interval=1
        else
            _next_interval=$(battery_adjusted_interval "$SLEEP_CHECK_INTERVAL_MINUTES")
        fi
    fi
}

# --- Tests: SLEEP state ---

test_sleep_to_active_on_presence() {
    current_state="$STATE_SLEEP"
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"home"}'
    handle_sleep
    assert_equals "active" "$current_state" "Should transition to active" &&
    assert_equals "30" "$_next_interval" "Next interval should be 30min"
}
run_test test_sleep_to_active_on_presence

test_sleep_stays_on_no_presence() {
    current_state="$STATE_SLEEP"
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"away"}'
    handle_sleep
    assert_equals "sleep" "$current_state" "Should stay in sleep" &&
    assert_equals "5" "$_next_interval" "Next interval should be 5min"
}
run_test test_sleep_stays_on_no_presence

test_sleep_stays_on_error() {
    current_state="$STATE_SLEEP"
    MOCK_WGET_FAIL=1
    handle_sleep
    assert_equals "sleep" "$current_state" "Should stay in sleep on error" &&
    assert_equals "5" "$_next_interval" "Next interval should be 5min"
    MOCK_WGET_FAIL=0
}
run_test test_sleep_stays_on_error

# --- Tests: ACTIVE state ---

test_active_stays_on_presence() {
    current_state="$STATE_ACTIVE"
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"home"}'
    handle_active
    assert_equals "active" "$current_state" "Should stay active" &&
    assert_equals "30" "$_next_interval" "Next interval should be 30min"
}
run_test test_active_stays_on_presence

test_active_to_grace_on_no_presence() {
    current_state="$STATE_ACTIVE"
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"away"}'
    handle_active
    assert_equals "grace" "$current_state" "Should transition to grace" &&
    assert_equals "5" "$_next_interval" "Next interval should be 5min (poll faster)"
}
run_test test_active_to_grace_on_no_presence

test_active_stays_on_error() {
    current_state="$STATE_ACTIVE"
    MOCK_WGET_FAIL=1
    handle_active
    assert_equals "active" "$current_state" "Should stay active on error" &&
    assert_equals "30" "$_next_interval" "Next interval should be 30min"
    MOCK_WGET_FAIL=0
}
run_test test_active_stays_on_error

# --- Tests: GRACE state ---

test_grace_to_active_on_presence() {
    current_state="$STATE_GRACE"
    grace_start_epoch=$(date +%s)
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"home"}'
    handle_grace
    assert_equals "active" "$current_state" "Should transition back to active" &&
    assert_equals "30" "$_next_interval" "Next interval should be 30min"
}
run_test test_grace_to_active_on_presence

test_grace_to_sleep_after_expiry() {
    current_state="$STATE_GRACE"
    # Set grace start to 20 minutes ago (> 15 min grace period)
    grace_start_epoch=$(( $(date +%s) - 1200 ))
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"away"}'
    handle_grace
    assert_equals "sleep" "$current_state" "Should transition to sleep after grace expires" &&
    assert_equals "5" "$_next_interval" "Next interval should be 5min"
}
run_test test_grace_to_sleep_after_expiry

test_grace_stays_during_period() {
    current_state="$STATE_GRACE"
    # Set grace start to 2 minutes ago (< 15 min grace period)
    grace_start_epoch=$(( $(date +%s) - 120 ))
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"away"}'
    handle_grace
    assert_equals "grace" "$current_state" "Should stay in grace" &&
    # Next interval should be 5min (sleep check interval)
    assert_equals "5" "$_next_interval" "Next interval should be 5min"
}
run_test test_grace_stays_during_period

# --- Tests: Battery safeguards ---

test_sleep_low_battery_extends_interval() {
    current_state="$STATE_SLEEP"
    MOCK_BATTERY_LEVEL=8
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"away"}'
    handle_sleep
    assert_equals "15" "$_next_interval" "Low battery should triple sleep interval"
    MOCK_BATTERY_LEVEL=85
}
run_test test_sleep_low_battery_extends_interval

test_active_critical_battery_extends_interval() {
    current_state="$STATE_ACTIVE"
    MOCK_BATTERY_LEVEL=3
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"home"}'
    handle_active
    assert_equals "180" "$_next_interval" "Critical battery should 6x active interval"
    MOCK_BATTERY_LEVEL=85
}
run_test test_active_critical_battery_extends_interval

# --- Tests: State persistence across handler calls ---

test_state_persisted_after_transition() {
    current_state="$STATE_SLEEP"
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"home"}'
    MOCK_BATTERY_LEVEL=85
    handle_sleep

    # Re-read state from file
    current_state=""
    read_state
    assert_equals "active" "$current_state" "Persisted state should be active"
}
run_test test_state_persisted_after_transition

# Teardown
rm -rf "$VAR_DIR"
