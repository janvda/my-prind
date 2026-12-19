# Replace Marlin and OctoPrint with Klipper on the Ender-3 V2 Neo

We decided to flash Klipper onto the Creality V4.2.2 mainboard (GD32F303, built as STM32F103 with the 28 KiB bootloader) and run the prind Klipper Stack with Fluidd on pi3two, instead of keeping Marlin 1.1.6 with OctoPrint (previously in `my-octoprint`). The Pi 3B does the motion planning, so the board only executes steps, which unlocks input shaping, pressure advance and a configuration kept in git rather than in firmware.

## Consequences

- Rolling back means re-flashing the original Creality Marlin `.bin` from an SD card (the V4.2.2 cannot dump its firmware). The `.bin` is not committed; the README links to the download.
- Cura keeps working, but the Start G-code must no longer rely on Marlin-only commands such as `M500`.
- The OctoPrint volume (plugins, Printer Profile) is not migrated; the Print Volume is re-declared in `printer.cfg`.
- The stack must fit in the 904 MB of RAM of the Pi 3B, so the MCU firmware is built on the MacBook, not on the Pi.
