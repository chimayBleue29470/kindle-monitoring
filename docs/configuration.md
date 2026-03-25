# Configuration Reference

> All configurable parameters for HA Monitor.

## Setup

```sh
cd /mnt/us/extensions/ha-monitor/config
cp ha-monitor.conf.example ha-monitor.conf
chmod 600 ha-monitor.conf
```

Edit `ha-monitor.conf` with your values. The file is sourced as a shell script, so use standard `KEY="value"` syntax.

## Parameters

### Home Assistant Connection

| Parameter | Default | Description |
|-----------|---------|-------------|
| `HA_URL` | *(required)* | Base URL of your Home Assistant instance (e.g., `http://192.168.1.100:8123`) |
| `HA_TOKEN` | *(required)* | Long-lived access token ([how to create one](ha-setup.md#create-a-long-lived-access-token)) |
| `PRESENCE_ENTITY` | *(required)* | Entity ID for presence detection -- supports any entity type: `binary_sensor`, `sensor`, `person`, etc. |
| `PRESENCE_STATE` | `on` | State value that means "present" (e.g., `on`, `home`, `guest`). Any other state is treated as absent. |
| `IMAGE_URL` | *(required)* | URL of the dashboard image from Lovelace Kindle Screensaver |

### Timing

| Parameter | Default | Description |
|-----------|---------|-------------|
| `SLEEP_CHECK_INTERVAL_MINUTES` | `5` | How often to check presence when no one is in the room |
| `ACTIVE_REFRESH_INTERVAL_MINUTES` | `30` | How often to refresh the dashboard when presence is detected |
| `GRACE_PERIOD_MINUTES` | `15` | How long to wait after presence is lost before entering deep sleep |

### Device

| Parameter | Default | Description |
|-----------|---------|-------------|
| `DEVICE_NAME` | `kindle` | Identifier for this Kindle (useful with multiple devices) |

### Network

| Parameter | Default | Description |
|-----------|---------|-------------|
| `WIFI_CONNECT_TIMEOUT_SECONDS` | `30` | Max time to wait for WiFi connection |
| `HTTP_TIMEOUT_SECONDS` | `15` | HTTP request timeout for HA API calls and image downloads |

### Display

| Parameter | Default | Description |
|-----------|---------|-------------|
| `FULL_REFRESH_INTERVAL` | `6` | Number of partial e-ink refreshes between full refreshes (reduces ghosting) |

### Debug

| Parameter | Default | Description |
|-----------|---------|-------------|
| `KEEP_WIFI` | `0` | Set to `1` to keep WiFi active between cycles. Useful for SSH debug sessions -- without this, WiFi is disabled after each cycle and your SSH connection drops. |

### Logging

| Parameter | Default | Description |
|-----------|---------|-------------|
| `LOG_LEVEL` | `INFO` | Log verbosity: `DEBUG`, `INFO`, `WARN`, `ERROR` |
| `LOG_MAX_SIZE_KB` | `512` | Max log file size in KB before rotation (old log moved to `.old`) |

## Battery Safeguards

These are built-in and not configurable:

| Battery Level | Behavior |
|---------------|----------|
| **> 10%** | Normal operation |
| **5--10%** | Polling intervals tripled, image downloads skipped |
| **< 5%** | Polling intervals multiplied by 6, image downloads skipped |

When image downloads are skipped, the last downloaded dashboard image continues to be displayed.

## State Machine

The daemon operates in three states:

1. **sleep** -- No presence detected. Minimal polling (presence check only, no image download). Device is suspended via RTC wakeup between checks.
2. **active** -- Presence detected. Full dashboard refresh cycle: download image, display it, suspend until next refresh.
3. **grace** -- Presence just lost. Continues refreshing for `GRACE_PERIOD_MINUTES` before returning to sleep. If presence returns during grace, transitions back to active immediately.

On network errors (WiFi failure, API timeout), the current state is preserved -- the daemon retries on the next cycle without changing state.

State is persisted to `var/state` so the daemon resumes correctly after a restart or reboot.

## Power Management

The daemon uses the Kindle's native powerd service for suspend/resume:

1. Release `preventScreenSaver` to let powerd transition to `readyToSuspend`
2. Poll `lipc-get-prop -s com.lab126.powerd state` every 30s until it reaches `readyToSuspend` (sleep-based polling is used instead of `lipc-wait-event`, which does not survive suspend/resume cycles on the PW5)
3. Set `rtcWakeup` alarm for the next cycle interval
4. Call `sleep` -- the process is frozen during suspend, wall-clock jumps forward on resume

During the polling wait, an **overlay guard** refreshes the dashboard image every 30 seconds to hide Kindle system overlays (clock, battery indicator) that appear during the screensaver phase.

If `readyToSuspend` times out (15 min) or `rtcWakeup` fails, the daemon falls back to a regular `sleep` call. The Kindle stays awake but idle, which uses more battery.

An upstart service (`/etc/upstart/ha-monitor.conf`) runs the daemon inside a wrapper loop. This is necessary because upstart cannot detect process death during suspend -- if the daemon dies, the loop restarts it after 5 seconds. Run `sh install.sh` to install it (requires `mount -o rw,remount /`).

## Display

- Dashboard images are 1236x1648 PNG (Paperwhite 5 native resolution)
- Images are displayed using the `eips` command
- Partial refreshes are fast but may leave ghosting; a full refresh clears it
- Full refresh happens every `FULL_REFRESH_INTERVAL` cycles (default: every 6th refresh)
- System overlays (clock, status bar) are hidden by unloading blanket modules and restored on shutdown
