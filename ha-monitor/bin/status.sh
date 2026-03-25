#!/bin/sh
# status.sh — Display current HA Monitor status on e-ink
# Called by KUAL menu or manually via SSH.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Source utilities
. "$SCRIPT_DIR/ha-utils.sh"

# Gather status info
if is_running; then
    _running="Running (PID $(read_pid))"
else
    _running="Stopped"
fi

_battery=$(battery_level)

if battery_is_charging; then
    _charging="yes"
else
    _charging="no"
fi

# Read persisted state
read_state
_state="${current_state:-unknown}"
_grace_start="${grace_start_epoch:-0}"
_last_image="${last_image_epoch:-0}"

# Format last update time
if [ "$_last_image" -gt 0 ] 2>/dev/null; then
    _last_update=$(date -d "@$_last_image" '+%H:%M' 2>/dev/null) || \
    _last_update=$(date -r "$_last_image" '+%H:%M' 2>/dev/null) || \
    _last_update="$_last_image"
else
    _last_update="never"
fi

# Output to stdout (SSH)
printf 'Service: %s\n' "$_running"
printf 'State:   %s\n' "$_state"
printf 'Battery: %s%% (charging: %s)\n' "$_battery" "$_charging"
printf 'Updated: %s\n' "$_last_update"

# Display on e-ink only with --screen flag
if [ "$1" = "--screen" ]; then
    _row=5
    display_text "$_row" 0 "=== HA Monitor Status ===";            _row=$(( _row + 2 ))
    display_text "$_row" 0 "Service: $_running";                    _row=$(( _row + 1 ))
    display_text "$_row" 0 "State:   $_state";                      _row=$(( _row + 1 ))
    display_text "$_row" 0 "Battery: ${_battery}% (charge: $_charging)"; _row=$(( _row + 1 ))
    display_text "$_row" 0 "Updated: $_last_update";                _row=$(( _row + 1 ))
fi
