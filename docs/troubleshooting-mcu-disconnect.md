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

## 5V VBUS Tape Mod Instructions

### USB-A Pinout
Looking into the USB-A plug (with the plastic tongue on top):

```text
 ┌─────────────────────────────────────────┐
 │  [ 1 ]     [ 2 ]     [ 3 ]     [ 4 ]    │  <-- Plastic tongue (contacts on top)
 │   +5V       D-        D+        GND     │
 ├─────────────────────────────────────────┤
 │                                         │  <-- Empty space
 └─────────────────────────────────────────┘
   ^ (Pin 1 - FAR LEFT)
```

- **Pin 1 (Far Left)**: **+5V VBUS** — **Cover this pin only**.
- **Pin 2**: Data - (D-)
- **Pin 3**: Data + (D+)
- **Pin 4 (Far Right)**: Ground (GND)

### Step-by-Step Procedure
1. Cut a small strip of electrical or Kapton tape (~1–1.5 mm wide, 6–8 mm long).
2. Using tweezers or a toothpick, place the tape over **Pin 1** (far left) along the plastic tongue.
3. Wrap the excess tape around the edge so it does not slide off when plugged in.
4. Ensure **Pins 2, 3, and 4** remain fully exposed.
5. Plug the cable into the Raspberry Pi.

### Verification Test
1. Turn **OFF** the printer power switch (24V).
2. Leave the Raspberry Pi **ON** with the USB cable connected.
3. Check the Ender-3 screen/LEDs:
   - **Success**: The printer screen and board remain completely dark and unpowered.
   - **Failed**: The printer screen or LEDs faintly glow (5V is still leaking through).
4. Turn **ON** the printer power switch and verify the printer connects (`curl http://pi3two.lan/printer/info` returns `"state": "ready"`).

## Motherboard Fan Rewiring (Constant 24V)

On stock Creality V4.2.2 boards, the motherboard fan is factory-wired to the controllable `PA0` part-cooling circuit. When printing PETG with low or zero part fan speed, the electronics enclosure overheats from the 90 °C bed.
- **Fix**: Move the motherboard cooling fan wires (Red `+` / Black `-`) to the **constant 24V screw terminals** on the board so the fan runs at 100% continuously whenever the printer is powered on.

<p align="center">
  <img src="../img/motherboard-fan-24v-rewire.jpg" alt="Motherboard fan rewired to constant 24V screw terminals" width="600px">
</p>

## Pi 3B USB Split-Transaction Fix (`dwc_otg.fiq_fsm_enable=0`)

When a High-Speed USB webcam (480 Mbps) and a Full-Speed serial device (12 Mbps CH340) share the single `dwc_otg` USB controller on the Raspberry Pi 3B, the kernel's FIQ state machine can drop split transactions under heavy video streaming, resulting in `urb stopped: -32`.
- **Fix**: Add `dwc_otg.fiq_fsm_enable=0` to `/boot/firmware/cmdline.txt` on the Pi to switch from hardware FIQ state machine to standard software interrupt scheduling.

## Remediation Checklist

- [x] **Rewire Motherboard Fan to Constant 24V**: Mainboard fan connected to constant 24V terminal block for continuous enclosure cooling.
- [x] **Disconnect 5V VBUS Line**: Severed the 5V red wire / taped pin 1 on the USB cable.
- [x] **Pi 3B USB Split-Transaction Parameter**: Applied `dwc_otg.fiq_fsm_enable=0` in `/boot/firmware/cmdline.txt`.
- [ ] **Shielded USB Cable with Ferrite Bead**: Use a short, high-quality shielded USB cable equipped with a ferrite bead.
- [ ] **Cable Routing**: Keep the USB data cable separated from the 24V power supply cables and stepper motor wiring looms.
- [ ] **Webcam Bandwidth Optimization**: Lower webcam framerate (e.g. `--desired-fps=5`) if needed.

## Recovery

To reset the MCU firmware and return the printer to a ready state:

```sh
curl -X POST http://pi3two.lan/printer/firmware_restart
```
