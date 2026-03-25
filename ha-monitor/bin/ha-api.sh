#!/bin/sh
# ha-api.sh — Home Assistant API interaction functions
# Sourced by other scripts. Do not execute directly.
#
# Requires ha-utils.sh to be sourced first (for logging, paths, config vars).
#
# Provides: check_presence(), download_dashboard()

# Check room presence via HA REST API.
# Returns: 0 = present, 1 = absent, 2 = error
check_presence() {
    _url="${HA_URL}/api/states/${PRESENCE_ENTITY}"
    _tmp_file="$VAR_DIR/presence.tmp"

    log_msg "DEBUG" "Checking presence: ${PRESENCE_ENTITY}"

    if ! wget -q -O "$_tmp_file" \
        -T "${HTTP_TIMEOUT_SECONDS:-15}" \
        --header="Authorization: Bearer ${HA_TOKEN}" \
        --header="Content-Type: application/json" \
        "$_url" 2>/dev/null || [ ! -s "$_tmp_file" ]; then
        log_msg "WARN" "Presence check failed (network error)"
        rm -f "$_tmp_file"
        return 2
    fi

    # Extract state value from JSON without jq
    # Matches "state":"<value>" — works with any state string
    _state=$(grep -o '"state":"[^"]*"' "$_tmp_file" | head -1 | sed 's/"state":"//;s/"//')
    rm -f "$_tmp_file"

    if [ -z "$_state" ]; then
        log_msg "WARN" "Could not parse presence state from response"
        return 2
    fi

    if [ "$_state" = "${PRESENCE_STATE:-on}" ]; then
        log_msg "DEBUG" "Presence: $_state (match)"
        return 0
    else
        log_msg "DEBUG" "Presence: $_state (no match, expected ${PRESENCE_STATE:-on})"
        return 1
    fi
}

# Download dashboard image from Lovelace Kindle Screensaver.
# Returns: 0 = success, 1 = failure
download_dashboard() {
    _tmp_image="$VAR_DIR/dashboard.tmp.png"

    log_msg "DEBUG" "Downloading dashboard image"

    if ! wget -q -O "$_tmp_image" \
        -T "${HTTP_TIMEOUT_SECONDS:-15}" \
        "$IMAGE_URL" 2>/dev/null || [ ! -s "$_tmp_image" ]; then
        log_msg "WARN" "Dashboard download failed"
        rm -f "$_tmp_image"
        return 1
    fi

    mv "$_tmp_image" "$DASHBOARD_FILE"
    log_msg "INFO" "Dashboard image updated"
    return 0
}
