#!/bin/bash
# test_api.sh — Tests for ha-api.sh functions

# Setup: source mocks, utils, then api
. "$TESTS_DIR/mocks/mock-commands.sh"
. "$PROJECT_DIR/ha-monitor/bin/ha-utils.sh"
. "$PROJECT_DIR/ha-monitor/bin/ha-api.sh"

# Override paths for tests
VAR_DIR=$(mktemp -d)
LOG_FILE="$VAR_DIR/ha-monitor.log"
DASHBOARD_FILE="$VAR_DIR/dashboard.png"
LOG_LEVEL="WARN"

# Set required config
HA_URL="http://test.local:8123"
HA_TOKEN="test-token"
PRESENCE_ENTITY="sensor.test_presence"
PRESENCE_STATE="guest"
IMAGE_URL="http://test.local:8123/local/dashboard.png"
HTTP_TIMEOUT_SECONDS=5

# --- Presence check tests ---

test_check_presence_match() {
    MOCK_WGET_FAIL=0
    MOCK_WGET_PRESENCE_RESPONSE='{"entity_id":"sensor.test_presence","state":"guest","attributes":{}}'
    check_presence
    assert_true "State matching PRESENCE_STATE should return 0" $?
}
run_test test_check_presence_match

test_check_presence_no_match() {
    MOCK_WGET_FAIL=0
    MOCK_WGET_PRESENCE_RESPONSE='{"entity_id":"sensor.test_presence","state":"away","attributes":{}}'
    check_presence
    _rc=$?
    assert_equals "1" "$_rc" "State not matching PRESENCE_STATE should return 1"
}
run_test test_check_presence_no_match

test_check_presence_different_state() {
    MOCK_WGET_FAIL=0
    MOCK_WGET_PRESENCE_RESPONSE='{"entity_id":"sensor.test_presence","state":"not_home","attributes":{}}'
    check_presence
    _rc=$?
    assert_equals "1" "$_rc" "Any non-matching state should return 1"
}
run_test test_check_presence_different_state

test_check_presence_network_error() {
    MOCK_WGET_FAIL=1
    check_presence
    _rc=$?
    assert_equals "2" "$_rc" "Network error should return 2"
    MOCK_WGET_FAIL=0
}
run_test test_check_presence_network_error

test_check_presence_malformed_json() {
    MOCK_WGET_FAIL=0
    MOCK_WGET_PRESENCE_RESPONSE='not json at all'
    check_presence
    _rc=$?
    assert_equals "2" "$_rc" "Malformed JSON should return 2"
}
run_test test_check_presence_malformed_json

test_check_presence_default_state() {
    # Without PRESENCE_STATE set, should default to "on"
    _saved="$PRESENCE_STATE"
    unset PRESENCE_STATE
    MOCK_WGET_FAIL=0
    MOCK_WGET_PRESENCE_RESPONSE='{"state":"on"}'
    check_presence
    assert_true "Default PRESENCE_STATE=on should match" $?
    PRESENCE_STATE="$_saved"
}
run_test test_check_presence_default_state

# --- Dashboard download tests ---

test_download_dashboard_success() {
    MOCK_WGET_FAIL=0
    MOCK_WGET_IMAGE_FAIL=0
    download_dashboard
    assert_true "Download should succeed" $? &&
    assert_file_exists "$DASHBOARD_FILE" "Dashboard file should exist"
}
run_test test_download_dashboard_success

test_download_dashboard_failure() {
    MOCK_WGET_IMAGE_FAIL=1
    download_dashboard
    assert_false "Download should fail" $?
    MOCK_WGET_IMAGE_FAIL=0
}
run_test test_download_dashboard_failure

test_download_dashboard_no_tmp_leak() {
    MOCK_WGET_IMAGE_FAIL=1
    download_dashboard
    _tmp="$VAR_DIR/dashboard.tmp.png"
    assert_equals "" "$(ls "$_tmp" 2>/dev/null)" "Temp file should be cleaned up on failure"
    MOCK_WGET_IMAGE_FAIL=0
}
run_test test_download_dashboard_no_tmp_leak

# Teardown
rm -rf "$VAR_DIR"
