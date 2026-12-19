# my-prind

Personal Klipper-based control stack for the Creality Ender-3 V2 Neo, run on the Raspberry Pi pi3two and driven from a MacBook.

## Language

**Klipper Stack**:
The set of containers that together control the printer: Klipper, Moonraker, one Frontend, the webcam streamer and the reverse proxy.
_Avoid_: OctoPrint Stack, prind, print server

**Frontend**:
The single web interface chosen to operate the printer (Fluidd). Only one Frontend runs at a time.
_Avoid_: Dashboard, UI, web interface

**Config Directory**:
The printer and Moonraker configuration files kept in this repository that the containers read at runtime.
_Avoid_: Settings, printer config

**Config Sync**:
Copying the Config Directory from the MacBook to the Pi so the containers see the current version before the Klipper Stack is (re)started.
_Avoid_: Deploy, upload

**MCU Firmware**:
The Klipper image flashed onto the printer mainboard, which only executes the stepping and heating commands sent by the Pi.
_Avoid_: Klipper build, board firmware

**Rollback Firmware**:
The original Creality Marlin image kept outside the repository, used to return the mainboard to its pre-Klipper state.
_Avoid_: Backup, stock firmware

**Print Volume**:
The reachable build space of the printer: 220 × 220 × 250 mm with the origin at the lower left. Klipper and the slicer must agree on it.
_Avoid_: Bed size, build plate size, position_max
