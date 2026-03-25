# Kindle Setup

> How to prepare your Kindle for HA Monitor.

## Supported Hardware

- **Kindle Paperwhite 5** (11th generation, model M2L3EK)
- Firmware **5.16.x** (tested on 5.16.3.1)
- Other Kindle models with KUAL support may work but are untested

## Prerequisites

- Jailbreak installed on the Kindle
- [KUAL](https://www.mobileread.com/forums/showthread.php?t=203326) (Kindle Unified Application Launcher) installed

## Jailbreak

Jailbreaking your Kindle is required to run custom extensions like HA Monitor. The process varies by model and firmware version.

**Resources:**
- [MobileRead Jailbreak thread](https://www.mobileread.com/forums/showthread.php?t=320564) -- Check compatibility with your model and firmware
- [WatchThis jailbreak](https://www.mobileread.com/forums/showthread.php?t=346037) -- For newer firmware versions

> **Warning:** Jailbreaking may void your warranty. Proceed at your own risk.

## KUAL Installation

KUAL provides the menu interface to start, stop, and check the status of HA Monitor directly from the Kindle.

1. Download KUAL from the [MobileRead thread](https://www.mobileread.com/forums/showthread.php?t=203326)
2. Connect your Kindle via USB
3. Copy the KUAL `.azw2` file to the Kindle's `documents` folder
4. Eject the Kindle safely

## SSH Access (Recommended)

SSH access is essential for initial setup, debugging, and monitoring logs.

1. Install [USBNetwork](https://www.mobileread.com/forums/showthread.php?t=186645) on your Kindle
2. Connect via USB and enable the network interface
3. SSH into your Kindle:
   ```sh
   ssh root@192.168.15.244
   ```

For WiFi-based SSH (needed for runtime debugging), ensure USBNetwork is configured for wireless access. You can find your Kindle's WiFi IP address in the Kindle's settings or via your router's DHCP table.

## Next Steps

Once KUAL and SSH are set up:

1. Follow the [Installation guide](../README.md#installation) to deploy HA Monitor
2. Configure [Home Assistant](ha-setup.md) with a presence sensor and the Lovelace Kindle Screensaver add-on
3. Edit your [configuration](configuration.md) file
