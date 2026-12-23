# Troubleshooting: Lost communication with MCU (CH340 USB)

## Symptoms

During printing (often 1–2 hours into a print, with bed at 90 °C and nozzle at 240 °C), Klipper abruptly shuts down with:

```text
Lost communication with MCU 'mcu'
Once the underlying issue is corrected, use the
"FIRMWARE_RESTART" command to reset the firmware, reload the
config, and restart the host software.
Printer is shutdown
```

## Diagnostic Evidence

### 1. Pi Kernel Ring Buffer (`dmesg`)
The CH340 USB-to-serial converter endpoint on the Creality V4.2.2 board stalls mid-print with error code `-32` (`-EPIPE` / broken pipe):

```text
[Wed Dec 23 08:34:24 2026] ch341-uart ttyUSB0: usb_serial_generic_read_bulk_callback - urb stopped: -32
[Wed Dec 23 10:45:03 2026] ch341-uart ttyUSB0: usb_serial_generic_read_bulk_callback - urb stopped: -32
```

### 2. Klipper Host Log (`klippy.log`)
Packet retransmissions continuously climb until hitting the 5.0 second RTO limit:

```text
Stats 10845.9: bytes_retransmit=1421 ...
Stats 10850.9: bytes_retransmit=1586 ...
Stats 14999.1: bytes_retransmit=138536 send_seq=115284 receive_seq=115281 rto=5.000
Lost communication with MCU 'mcu'
```

## Root Causes

1. **5V VBUS Backpowering & Ground Loops**:
   The Raspberry Pi 3B feeds 5V over the USB cable (VBUS) to the Ender-3 V4.2.2 mainboard, which is simultaneously powered by its 24V power supply. High-current PWM switching from the bed heater (90 °C) and hotend (240 °C) causes ground potential fluctuations and voltage noise on the CH340 chip, causing the USB serial controller to hang (`urb stopped: -32`).
2. **Electromagnetic Interference (EMI)**:
   Unshielded or long USB cables running close to 24V power supply wires or stepper motor harnesses pick up inductive noise spikes.

## Remediation Checklist

- [ ] **Tape the 5V VBUS pin**: Apply a small strip of electrical or Kapton tape over pin 1 (5V VBUS) on the USB-A plug connecting the Pi to the printer, or use a data-only USB cable / USB power blocker.
- [ ] **Shielded USB Cable with Ferrite Bead**: Use a short, high-quality shielded USB cable equipped with a ferrite bead.
- [ ] **Cable Routing**: Keep the USB data cable separated from the 24V power supply cables and stepper motor wiring looms.
- [ ] **Pi Power Supply**: Verify the Pi 3B is powered by an official or stable 5V 2.5A+ power supply.

## Recovery

To reset the MCU firmware and return the printer to a ready state:

```sh
curl -X POST http://pi3two.lan/printer/firmware_restart
```
