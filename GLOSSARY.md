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

**Calibration**:
A measurement run, started by the user at the printer, whose result is stored so later prints behave consistently. In scope: heater tuning, Z Offset, Bed Mesh, extruder feed distance, Input Shaping, Pressure Advance, and Maximum Volumetric Flow.
_Avoid_: Tuning, setup, levelling

**Input Shaping**:
The resonance compensation algorithm in Klipper that cancels vibration frequencies on X and Y axes to reduce ringing without lowering acceleration.
_Avoid_: Resonance tuning, anti-vibration

**Pressure Advance**:
The extruder compensation method that regulates nozzle pressure during acceleration and deceleration to eliminate corner bulging and blobbing.
_Avoid_: Linear advance, advance K

**Max Volumetric Flow**:
The maximum volume of plastic the hotend can melt and extrude per second (mm³/s), serving as the hard ceiling for linear print speeds across varying layer heights and line widths.
_Avoid_: Melt rate, maximum flow rate, volumetric speed limit

**Z Offset**:
The distance between the probe trigger point and the nozzle touching the bed, verified at printing temperature.
_Avoid_: Babystep, first layer height

**Bed Mesh**:
The map of how far the bed surface deviates from flat, dynamically probed across the active print boundary at the start of every print and used to compensate the first layers. It is never stored between prints.
_Avoid_: Levelling, bed levelling

**Exclude Object**:
The Klipper and Moonraker feature that parses G-code object labels to calculate active print boundaries for adaptive bed meshing and permit runtime cancellation of individual parts.
_Avoid_: Cancel object, part rejector

**Saved Config**:
The results of Calibrations written back by Klipper on the Pi, which exist only there until copied into the Config Directory. A Config Sync before that copy discards them.
_Avoid_: Autosave, SAVE_CONFIG block

