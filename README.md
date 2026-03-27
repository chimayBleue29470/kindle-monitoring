# Kindle Monitoring

> Turn a jailbroken Kindle Paperwhite 5 into a low-power, presence-aware e-ink dashboard for Home Assistant.

## Overview

Kindle Monitoring is a [KUAL](https://www.mobileread.com/forums/showthread.php?t=203326) extension that displays Home Assistant dashboards on a Kindle's e-ink screen. The display is driven by **room presence detection**: the Kindle wakes up and shows your dashboard when you're in the room, and enters deep sleep when you leave -- maximizing battery life.

It pairs with the [Lovelace Kindle Screensaver](https://github.com/sibbl/hass-lovelace-kindle-screensaver) Home Assistant add-on, which renders a Lovelace dashboard view as a 1236x1648 PNG image for the Kindle's e-ink display.

**Tested on:** Kindle Paperwhite 5 (M2L3EK, 11th gen), firmware 5.16.3.1

### How It Works

```
┌─────────┐  presence on   ┌─────────┐  presence off  ┌─────────┐  timeout  ┌─────────┐
│  SLEEP  │ ─────────────> │  ACTIVE │ ─────────────> │  GRACE  │ ───────> │  SLEEP  │
│ (poll)  │                │(refresh)│ <───────────── │ (poll)  │          │         │
└─────────┘                └─────────┘  presence on   └─────────┘          └─────────┘
```

- **Sleep**: Suspends the device using RTC wakeup. Wakes every 5 min to check presence via a lightweight HA API call (no image download).
- **Active**: Downloads and displays the dashboard image every 60 min by default (configurable). WiFi is enabled only during the API call and image download.
- **Grace**: 15 min buffer after presence is lost before returning to sleep. If presence returns, transitions back to active immediately.

State, intervals, and grace period are all configurable.

### Key Features

- **Direct kernel suspend-to-RAM** -- Disables WiFi (the wireless driver blocks suspend with `EBUSY` if active), then writes to `/sys/power/state`; the kernel freezes the process until the RTC alarm fires, waking the device fully autonomously — no manual interaction required
- **WiFi management** -- WiFi enabled only during API calls and image downloads, then immediately disabled
- **Battery optimization** -- Intervals triple below 10% battery, 6x below 5%; image downloads skip entirely below 10%
- **Upstart service** -- Auto-restarts after suspend/reboot via Kindle's upstart init system
- **Flexible presence detection** -- Works with any HA entity type (`binary_sensor`, `sensor`, `person`, etc.) and any state value
- **KUAL integration** -- Start, stop, and check status from the Kindle menu (`menu.json`)
- **E-ink refresh management** -- Alternates partial and full refreshes to balance speed and ghosting

## Prerequisites

- A jailbroken **Kindle Paperwhite 5** (11th gen) or compatible model with [KUAL](https://www.mobileread.com/forums/showthread.php?t=203326) -- see [Kindle Setup](docs/kindle-setup.md)
- [Home Assistant](https://www.home-assistant.io/) with the [Lovelace Kindle Screensaver](https://github.com/sibbl/hass-lovelace-kindle-screensaver) add-on (v1.0.15+)
- A presence detection sensor in Home Assistant (e.g., Aqara FP2, Hue Motion, ESPHome PIR)
- WiFi network accessible by both the Kindle and Home Assistant

## Installation

1. Download or clone this repository

2. Copy the `ha-monitor` folder to your Kindle:
   ```sh
   scp -r ha-monitor/ root@<kindle-ip>:/mnt/us/extensions/
   ```

3. Create your configuration:
   ```sh
   ssh root@<kindle-ip>
   cd /mnt/us/extensions/ha-monitor/config
   cp ha-monitor.conf.example ha-monitor.conf
   chmod 600 ha-monitor.conf
   ```

4. Edit `ha-monitor.conf` with your values (see [Configuration Reference](docs/configuration.md))

5. Install the upstart service (optional but recommended -- enables auto-restart after suspend):
   ```sh
   mount -o rw,remount /
   sh /mnt/us/extensions/ha-monitor/bin/install.sh
   ```

6. Open KUAL on your Kindle and select **HA Monitor+ > Start**

## Configuration

See the [Configuration Reference](docs/configuration.md) for all parameters.

Key settings in `ha-monitor.conf`:

```sh
HA_URL="http://192.168.1.100:8123"      # Your HA instance
HA_TOKEN="your-long-lived-access-token"  # See HA Setup guide
PRESENCE_ENTITY="sensor.room_presence"   # Any HA entity (binary_sensor, sensor, person, etc.)
PRESENCE_STATE="home"                    # State value meaning "present" (default: "on")
IMAGE_URL="http://192.168.1.100:5000"    # Lovelace Kindle Screensaver URL
```

## KUAL Menu

The extension registers two menu entries under **HA Monitor+** in KUAL:

| Menu Entry | Script | Description |
|------------|--------|-------------|
| **Start** | `bin/start.sh` | Validates config, installs upstart service, starts the daemon |
| **Stop** | `bin/stop.sh` | Sends SIGTERM, restores WiFi/overlays |

These are defined in `config.xml` (extension metadata) and `menu.json` (menu structure).

> **Note:** The daemon is started manually via KUAL after each reboot. Once running, it operates fully autonomously — the upstart service only respawns it if it crashes unexpectedly.

## Architecture

The extension is a set of POSIX shell scripts designed for the Kindle's constrained BusyBox environment. The main daemon (`ha-monitor.sh`) runs a state machine loop:

1. Enable WiFi
2. Check presence via HA REST API (`wget` + JSON parsing)
3. If present, download dashboard PNG from Lovelace Kindle Screensaver
4. Display image on e-ink screen (`eips`)
5. Disable WiFi
6. Set RTC wakealarm, enter deep sleep via `/sys/power/state` (write blocks in kernel until RTC fires)
7. Resume on RTC alarm or button press, repeat

Power management uses direct kernel suspend-to-RAM via `/sys/power/state`. Before suspending, WiFi is disabled and the driver is given 5 seconds to fully release its PM locks (the wireless driver blocks suspend with `EBUSY` if still active). The RTC wakeup alarm is written to `/sys/class/rtc/rtc0/wakealarm` as an absolute epoch, then `echo mem > /sys/power/state` is issued. This write() call blocks in the kernel — the process is kernel-frozen, not SIGSTOP'd — and returns automatically when the RTC fires or the user presses the power button. No manual interaction is required.

System overlays (clock, battery indicator) are hidden by unloading the `screen_saver` and `status_bar` blanket modules before suspend. The e-ink display is bistable and holds the dashboard image during the sleep period without power.

The upstart service (`/etc/upstart/ha-monitor.conf`) is installed by `install.sh` (requires `mount -o rw,remount /`). It does **not** auto-start on boot — the daemon is launched manually via KUAL. The `respawn` directive acts as a safety net if the daemon crashes unexpectedly.

## Project Structure

```
ha-monitor/                   # KUAL extension (deployed to Kindle)
├── config.xml                # KUAL metadata
├── menu.json                 # KUAL menu (Start/Stop/Status)
├── config/
│   ├── ha-monitor.conf.example   # Example configuration
│   └── ha-monitor.upstart        # Upstart service definition
├── bin/
│   ├── ha-monitor.sh         # Main daemon (state machine loop)
│   ├── ha-utils.sh           # Shared utilities (WiFi, display, power, battery, state)
│   ├── ha-api.sh             # Home Assistant REST API (presence check, image download)
│   ├── start.sh              # Start service (upstart or background fallback)
│   ├── stop.sh               # Stop service (graceful shutdown)
│   ├── status.sh             # Show status (stdout + optional e-ink display)
│   └── install.sh            # Install upstart service to /etc/upstart/
└── var/                      # Runtime data (logs, state, images) -- gitignored
tests/
├── test-runner.sh            # Minimal test framework
├── test_utils.sh             # Tests for ha-utils.sh
├── test_api.sh               # Tests for ha-api.sh
├── test_state_machine.sh     # Tests for state machine transitions
└── mocks/
    └── mock-commands.sh      # Mock Kindle commands (lipc-*, eips, wget)
docs/
├── configuration.md          # All config parameters and defaults
├── ha-setup.md               # Home Assistant setup guide
└── kindle-setup.md           # Kindle jailbreak and preparation guide
```

## Debugging

1. SSH into your Kindle:
   ```sh
   ssh root@<kindle-ip>
   ```

2. Enable debug mode in `ha-monitor.conf`:
   ```sh
   KEEP_WIFI=1       # Keeps WiFi on between cycles so SSH stays connected
   LOG_LEVEL="DEBUG"  # Verbose logging
   ```

3. Tail the log:
   ```sh
   tail -f /mnt/us/extensions/ha-monitor/var/ha-monitor.log
   ```

4. Check status:
   ```sh
   sh /mnt/us/extensions/ha-monitor/bin/status.sh          # Terminal output
   sh /mnt/us/extensions/ha-monitor/bin/status.sh --screen  # Also display on e-ink
   ```

## Documentation

- [Kindle Setup](docs/kindle-setup.md) -- Jailbreak, KUAL, SSH access
- [Home Assistant Setup](docs/ha-setup.md) -- Token, presence sensor, Lovelace Kindle Screensaver
- [Configuration Reference](docs/configuration.md) -- All parameters and defaults

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

## License

This project is licensed under the [MIT License](LICENSE).
