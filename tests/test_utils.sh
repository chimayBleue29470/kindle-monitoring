#!/bin/bash
# test_utils.sh — Tests for ha-utils.sh functions

# Setup: source mocks then utils
. "$TESTS_DIR/mocks/mock-commands.sh"
. "$PROJECT_DIR/ha-monitor/bin/ha-utils.sh"

# Override VAR_DIR for tests
VAR_DIR=$(mktemp -d)
LOG_FILE="$VAR_DIR/ha-monitor.log"
STATE_FILE="$VAR_DIR/state"
PID_FILE="$VAR_DIR/ha-monitor.pid"

# --- Config loading tests ---

test_load_config_missing_file() {
    _saved_config="$CONFIG_FILE"
    CONFIG_FILE="$VAR_DIR/nonexistent.conf"
    load_config 2>/dev/null
    _rc=$?
    CONFIG_FILE="$_saved_config"
    assert_equals "1" "$_rc" "Missing config file should return 1"
}
run_test test_load_config_missing_file

test_load_config_missing_ha_url() {
    _saved_config="$CONFIG_FILE"
    CONFIG_FILE="$VAR_DIR/test.conf"
    # Must unset vars since earlier tests/files may have set them in this shell
    unset HA_URL HA_TOKEN PRESENCE_ENTITY IMAGE_URL
    printf 'HA_TOKEN="tok"\nPRESENCE_ENTITY="sensor.x"\nIMAGE_URL="http://x"\n' > "$CONFIG_FILE"
    load_config 2>/dev/null
    _rc=$?
    CONFIG_FILE="$_saved_config"
    assert_equals "1" "$_rc" "Missing HA_URL should return 1"
}
run_test test_load_config_missing_ha_url

test_load_config_missing_ha_token() {
    _saved_config="$CONFIG_FILE"
    CONFIG_FILE="$VAR_DIR/test.conf"
    unset HA_URL HA_TOKEN PRESENCE_ENTITY IMAGE_URL
    printf 'HA_URL="http://x"\nPRESENCE_ENTITY="sensor.x"\nIMAGE_URL="http://x"\n' > "$CONFIG_FILE"
    load_config 2>/dev/null
    _rc=$?
    CONFIG_FILE="$_saved_config"
    assert_equals "1" "$_rc" "Missing HA_TOKEN should return 1"
}
run_test test_load_config_missing_ha_token

test_load_config_missing_presence_entity() {
    _saved_config="$CONFIG_FILE"
    CONFIG_FILE="$VAR_DIR/test.conf"
    unset HA_URL HA_TOKEN PRESENCE_ENTITY IMAGE_URL
    printf 'HA_URL="http://x"\nHA_TOKEN="tok"\nIMAGE_URL="http://x"\n' > "$CONFIG_FILE"
    load_config 2>/dev/null
    _rc=$?
    CONFIG_FILE="$_saved_config"
    assert_equals "1" "$_rc" "Missing PRESENCE_ENTITY should return 1"
}
run_test test_load_config_missing_presence_entity

test_load_config_missing_image_url() {
    _saved_config="$CONFIG_FILE"
    CONFIG_FILE="$VAR_DIR/test.conf"
    unset HA_URL HA_TOKEN PRESENCE_ENTITY IMAGE_URL
    printf 'HA_URL="http://x"\nHA_TOKEN="tok"\nPRESENCE_ENTITY="sensor.x"\n' > "$CONFIG_FILE"
    load_config 2>/dev/null
    _rc=$?
    CONFIG_FILE="$_saved_config"
    assert_equals "1" "$_rc" "Missing IMAGE_URL should return 1"
}
run_test test_load_config_missing_image_url

test_load_config_applies_defaults() {
    _saved_config="$CONFIG_FILE"
    CONFIG_FILE="$VAR_DIR/test.conf"
    # Unset optional vars so defaults apply
    unset PRESENCE_STATE SLEEP_CHECK_INTERVAL_MINUTES ACTIVE_REFRESH_INTERVAL_MINUTES
    unset GRACE_PERIOD_MINUTES DEVICE_NAME KEEP_WIFI LOG_LEVEL LOG_MAX_SIZE_KB
    printf 'HA_URL="http://x"\nHA_TOKEN="tok"\nPRESENCE_ENTITY="sensor.x"\nIMAGE_URL="http://x"\n' > "$CONFIG_FILE"
    load_config 2>/dev/null
    _rc=$?
    CONFIG_FILE="$_saved_config"
    assert_equals "0" "$_rc" "Valid config should return 0" &&
    assert_equals "on" "$PRESENCE_STATE" "Default PRESENCE_STATE should be on" &&
    assert_equals "5" "$SLEEP_CHECK_INTERVAL_MINUTES" "Default sleep interval should be 5" &&
    assert_equals "60" "$ACTIVE_REFRESH_INTERVAL_MINUTES" "Default active interval should be 60" &&
    assert_equals "15" "$GRACE_PERIOD_MINUTES" "Default grace period should be 15" &&
    assert_equals "0" "$KEEP_WIFI" "Default KEEP_WIFI should be 0" &&
    assert_equals "INFO" "$LOG_LEVEL" "Default LOG_LEVEL should be INFO"
}
run_test test_load_config_applies_defaults

test_load_config_preserves_custom_presence_state() {
    _saved_config="$CONFIG_FILE"
    CONFIG_FILE="$VAR_DIR/test.conf"
    printf 'HA_URL="http://x"\nHA_TOKEN="tok"\nPRESENCE_ENTITY="sensor.x"\nIMAGE_URL="http://x"\nPRESENCE_STATE="home"\n' > "$CONFIG_FILE"
    load_config 2>/dev/null
    _rc=$?
    CONFIG_FILE="$_saved_config"
    assert_equals "0" "$_rc" "Config should load" &&
    assert_equals "home" "$PRESENCE_STATE" "Custom PRESENCE_STATE should be preserved"
}
run_test test_load_config_preserves_custom_presence_state

# --- Logging tests ---

test_log_msg_writes_to_file() {
    LOG_LEVEL="DEBUG"
    log_msg "INFO" "test message"
    assert_file_exists "$LOG_FILE" &&
    assert_file_contains "$LOG_FILE" "test message" &&
    assert_file_contains "$LOG_FILE" "\\[INFO\\]"
}
run_test test_log_msg_writes_to_file

test_log_msg_respects_level() {
    LOG_LEVEL="WARN"
    rm -f "$LOG_FILE"
    log_msg "DEBUG" "should not appear"
    log_msg "INFO" "should not appear either"
    if [ -f "$LOG_FILE" ]; then
        # File may exist from rotation message but should not contain our messages
        if grep -q "should not appear" "$LOG_FILE" 2>/dev/null; then
            printf '    FAIL: DEBUG/INFO messages logged at WARN level\n' >&2
            return 1
        fi
    fi
    return 0
}
run_test test_log_msg_respects_level

test_log_msg_warn_at_warn_level() {
    LOG_LEVEL="WARN"
    rm -f "$LOG_FILE"
    log_msg "WARN" "warning message"
    assert_file_contains "$LOG_FILE" "warning message"
}
run_test test_log_msg_warn_at_warn_level

test_log_rotation() {
    LOG_MAX_SIZE_KB=1
    rm -f "$LOG_FILE" "$LOG_FILE.old"
    # Write more than 1KB
    _i=0
    while [ "$_i" -lt 50 ]; do
        printf 'x]%.0s' $(seq 1 30) >> "$LOG_FILE"
        printf '\n' >> "$LOG_FILE"
        _i=$(( _i + 1 ))
    done
    log_msg "INFO" "trigger rotation"
    assert_file_exists "$LOG_FILE.old" "Log should have been rotated"
    LOG_MAX_SIZE_KB=512
}
run_test test_log_rotation

# --- Battery tests ---

test_battery_level() {
    MOCK_BATTERY_LEVEL=72
    _level=$(battery_level)
    assert_equals "72" "$_level" "Battery level should be 72"
}
run_test test_battery_level

test_battery_is_charging_true() {
    MOCK_IS_CHARGING=1
    battery_is_charging
    assert_true "Should be charging" $?
}
run_test test_battery_is_charging_true

test_battery_is_charging_false() {
    MOCK_IS_CHARGING=0
    battery_is_charging
    assert_false "Should not be charging" $?
}
run_test test_battery_is_charging_false

test_battery_adjusted_interval_normal() {
    MOCK_BATTERY_LEVEL=50
    _result=$(battery_adjusted_interval 5)
    assert_equals "5" "$_result" "Normal battery: interval unchanged"
}
run_test test_battery_adjusted_interval_normal

test_battery_adjusted_interval_low() {
    MOCK_BATTERY_LEVEL=8
    _result=$(battery_adjusted_interval 5)
    assert_equals "15" "$_result" "Low battery (<10%): interval x3"
}
run_test test_battery_adjusted_interval_low

test_battery_adjusted_interval_critical() {
    MOCK_BATTERY_LEVEL=3
    _result=$(battery_adjusted_interval 5)
    assert_equals "30" "$_result" "Critical battery (<5%): interval x6"
}
run_test test_battery_adjusted_interval_critical

test_battery_skip_image_low() {
    MOCK_BATTERY_LEVEL=8
    battery_skip_image
    assert_true "Should skip image at 8%" $?
}
run_test test_battery_skip_image_low

test_battery_skip_image_normal() {
    MOCK_BATTERY_LEVEL=50
    battery_skip_image
    assert_false "Should not skip image at 50%" $?
}
run_test test_battery_skip_image_normal

# --- State persistence tests ---

test_write_and_read_state() {
    write_state "active" "1000" "2000"
    current_state=""
    grace_start_epoch=0
    last_image_epoch=0
    read_state
    assert_equals "active" "$current_state" "State should be active" &&
    assert_equals "1000" "$grace_start_epoch" "Grace start should be 1000" &&
    assert_equals "2000" "$last_image_epoch" "Last image should be 2000"
}
run_test test_write_and_read_state

test_read_state_defaults() {
    rm -f "$STATE_FILE"
    current_state=""
    grace_start_epoch=""
    last_image_epoch=""
    read_state
    assert_equals "sleep" "$current_state" "Default state should be sleep" &&
    assert_equals "0" "$grace_start_epoch" "Default grace start should be 0" &&
    assert_equals "0" "$last_image_epoch" "Default last image should be 0"
}
run_test test_read_state_defaults

# --- PID tests ---

test_write_and_read_pid() {
    write_pid
    _pid=$(read_pid)
    assert_equals "$$" "$_pid" "PID should match current process"
}
run_test test_write_and_read_pid

test_is_running_true() {
    write_pid
    is_running
    assert_true "Current process should be running" $?
}
run_test test_is_running_true

test_is_running_false_no_pid() {
    rm -f "$PID_FILE"
    is_running
    assert_false "No PID file means not running" $?
}
run_test test_is_running_false_no_pid

# --- WiFi tests ---

test_wifi_enable() {
    MOCK_WIFI_ENABLED=0
    wifi_enable
    assert_equals "1" "$MOCK_WIFI_ENABLED" "WiFi should be enabled"
}
run_test test_wifi_enable

test_wifi_disable() {
    MOCK_WIFI_ENABLED=1
    wifi_disable
    assert_equals "0" "$MOCK_WIFI_ENABLED" "WiFi should be disabled"
}
run_test test_wifi_disable

test_wifi_wait_connected_immediate() {
    MOCK_WIFI_STATE="CONNECTED"
    WIFI_CONNECT_TIMEOUT_SECONDS=2
    wifi_wait_connected
    assert_true "Should connect immediately" $?
}
run_test test_wifi_wait_connected_immediate

test_wifi_wait_connected_timeout() {
    MOCK_WIFI_STATE="DISCONNECTED"
    WIFI_CONNECT_TIMEOUT_SECONDS=1
    wifi_wait_connected
    assert_false "Should timeout" $?
}
run_test test_wifi_wait_connected_timeout

# --- Display tests ---

test_display_image_increments_counter() {
    _refresh_count=0
    printf 'FAKE' > "$VAR_DIR/test.png"
    display_image "$VAR_DIR/test.png"
    assert_equals "1" "$MOCK_EIPS_CALLS" "eips should be called once"
    rm -f "$VAR_DIR/test.png"
}
run_test test_display_image_increments_counter

test_display_image_missing_file() {
    LOG_LEVEL="ERROR"
    display_image "$VAR_DIR/nonexistent.png"
    assert_false "Should fail for missing file" $?
}
run_test test_display_image_missing_file

# --- Cleanup ---

test_cleanup_restores_state() {
    MOCK_WIFI_ENABLED=1
    MOCK_SCREENSAVER_PREVENTED=1
    write_pid
    cleanup
    assert_equals "0" "$MOCK_SCREENSAVER_PREVENTED" "Screensaver should be restored" &&
    assert_equals "0" "$MOCK_WIFI_ENABLED" "WiFi should be disabled"
    if [ -f "$PID_FILE" ]; then
        printf '    FAIL: PID file should be removed\n' >&2
        return 1
    fi
}
run_test test_cleanup_restores_state

# Teardown
rm -rf "$VAR_DIR"
