#!/bin/bash
# test-runner.sh — Minimal test framework for HA Monitor
#
# Usage: sh tests/test-runner.sh
#
# Runs all test_* functions in test files and reports results.

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$TESTS_DIR/.." && pwd)"

_tests_run=0
_tests_passed=0
_tests_failed=0
_fail_details=""

# --- Assertions ---

assert_equals() {
    _expected="$1"
    _actual="$2"
    _msg="${3:-"Expected '$_expected', got '$_actual'"}"

    if [ "$_expected" = "$_actual" ]; then
        return 0
    else
        printf '    FAIL: %s\n' "$_msg" >&2
        return 1
    fi
}

assert_true() {
    _msg="${1:-"Expected true (0)"}"
    _result="$2"

    if [ "$_result" -eq 0 ] 2>/dev/null; then
        return 0
    else
        printf '    FAIL: %s (got %s)\n' "$_msg" "$_result" >&2
        return 1
    fi
}

assert_false() {
    _msg="${1:-"Expected false (non-0)"}"
    _result="$2"

    if [ "$_result" -ne 0 ] 2>/dev/null; then
        return 0
    else
        printf '    FAIL: %s (got 0, expected non-0)\n' "$_msg" >&2
        return 1
    fi
}

assert_file_exists() {
    _file="$1"
    _msg="${2:-"File should exist: $_file"}"

    if [ -f "$_file" ]; then
        return 0
    else
        printf '    FAIL: %s\n' "$_msg" >&2
        return 1
    fi
}

assert_file_contains() {
    _file="$1"
    _pattern="$2"
    _msg="${3:-"File '$_file' should contain '$_pattern'"}"

    if grep -q "$_pattern" "$_file" 2>/dev/null; then
        return 0
    else
        printf '    FAIL: %s\n' "$_msg" >&2
        return 1
    fi
}

# --- Runner ---

run_test() {
    _test_name="$1"
    _tests_run=$(( _tests_run + 1 ))

    if "$_test_name"; then
        _tests_passed=$(( _tests_passed + 1 ))
        printf '  PASS: %s\n' "$_test_name"
    else
        _tests_failed=$(( _tests_failed + 1 ))
        _fail_details="${_fail_details}  FAIL: ${_test_name}\n"
        printf '  FAIL: %s\n' "$_test_name"
    fi
}

# --- Discover and run test files ---

printf '=== HA Monitor Test Suite ===\n\n'

for test_file in "$TESTS_DIR"/test_*.sh; do
    if [ ! -f "$test_file" ]; then
        continue
    fi

    _test_basename=$(basename "$test_file")
    printf '[%s]\n' "$_test_basename"

    # Source the test file in a clean subshell-like env
    . "$test_file"

    printf '\n'
done

# --- Summary ---

printf '=== Results ===\n'
printf 'Total: %d | Passed: %d | Failed: %d\n' "$_tests_run" "$_tests_passed" "$_tests_failed"

if [ "$_tests_failed" -gt 0 ]; then
    printf '\nFailed tests:\n'
    printf '%b' "$_fail_details"
    exit 1
fi

exit 0
