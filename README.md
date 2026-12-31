<p align=center><img src=img/prind-logo.png height=400px></p>

> [!WARNING]
> This is a **public** GitHub repository. Anyone can read it and its history. Never commit secrets such as passwords, API keys, bot tokens (`bot_token`, `auth_token`) or other private data (see `config/telegram.conf`, `moonraker-obico.cfg`).

# prind
[![Build and Publish Images](https://github.com/mkuf/prind/actions/workflows/image-build-and-publish-schedule.yaml/badge.svg)](https://github.com/mkuf/prind/actions/workflows/image-build-and-publish-schedule.yaml)

prind allows you to run the software for your 3D printer in Docker containers, eliminating any dependencies on the operating system.  
This means you can use end-of-life or cutting-edge operating systems, and anything in between.

With a single command, you can start up Klipper and its accompanying applications.

## My setup (fork)

Creality Ender-3 V2 Neo (V4.2.2 board, GD32F303, CR Touch) controlled by Klipper + Fluidd on the Raspberry Pi `pi3two`, deployed from a MacBook. See [GLOSSARY.md](GLOSSARY.md) and [docs/adr](docs/adr).

### Deploy from the MacBook

The remote docker context cannot bind-mount `./config` (see [ADR 0002](docs/adr/0002-deploy-via-docker-context-with-rsynced-config.md)), so always use `make`, which syncs `config/` to `pi@pi3two.lan:/home/pi/my-prind` first:

```sh
docker context use pi3two
make up          # Config Sync + docker compose --profile fluidd up -d
make restart     # Config Sync + restart klipper and moonraker after editing config/
make klippy-log  # logs are not sent to docker, read klippy.log
make down
```

The UI is at `http://pi3two.lan` (the `avahi-alias` service of the pi3two project is not used).

### Build the MCU firmware

Config: `config/build.config` (STM32F103, 28KiB bootloader, USART1 PA10/PA9, as in Klipper's `config/printer-creality-ender3-v2-neo-2022.cfg`). Build on the MacBook, not on the Pi: the tools image is ~7 GB and the Pi's SD card is only 8 GB. The Lima VM mounts host paths read-only, so feed the config through stdin and copy the result out:

```sh
limactl start default    # provides the `colima` docker context
docker --context colima create -i --name klipper-build -w /opt/klipper --entrypoint bash \
  mkuf/klipper:latest-tools -c 'cat > .config && make olddefconfig >/dev/null && make -j4 2>&1 | tail -3'
docker --context colima start -ai klipper-build < config/build.config
mkdir -p out && docker --context colima cp klipper-build:/opt/klipper/out/klipper.bin out/klipper.bin
docker --context colima rm klipper-build
limactl stop default
```

### Flash the board

The V4.2.2 bootloader only flashes a `.bin` whose name differs from the one flashed last, so never reuse a name. Use a small (<= 4 GB, ideally 2 GB) SD card; users report needing to try several cards and USB cables. Hardware facts verified against Klipper's `config/printer-creality-ender3-v2-neo-2022.cfg`, which states it also works for the GD32F303-based Creality 4.2.2 board.

1. Keep the Rollback Firmware (see below) on your Mac before you start.
2. Format the SD card as FAT32 (forum reports recommend a 4096-byte allocation unit; macOS Disk Utility does not let you choose it, so if the flash fails, retry with a different card, cable or formatting tool). Double-check the disk identifier with `diskutil list external physical` before erasing, and never `ls` a card you did not format: a failing card can hang `ls` and `diskutil` until the Mac is rebooted.
3. Copy only `out/klipper.bin`, renamed to a short unique name such as `e121926a.bin` (E, date, attempt letter). Exactly one file must be on the card. Eject cleanly and check the file size is 41700 bytes (SHA-256 of the 2026-12-19 build: `7e484d00a1456ef19e34b3c4c2c29237a767442cf8bdac6a0b6f0321f954a762`).
4. Power the printer off, insert the card, power on. The screen stays on the Creality logo or blank; wait about 1 minute. There is no progress indicator.
5. Power off and remove the card, then power on again. The USB cable to the Pi stays connected throughout.
6. Check `ls /dev/serial/by-id` on the Pi still shows `usb-1a86_USB_Serial-if00-port0`. Marlin shows up as the same CH340 device, so this does not prove the flash worked; step 7 does.
7. `make up`, then `make klippy-log`: the log must contain `Loaded MCU 'mcu' 143 commands (v0.14.0-...` with the version of your build, and `curl http://pi3two.lan/printer/info` must return `"state":"ready"`. If the MCU never connects, try another SD card or USB cable, then the `STM32F103GD_DISABLE_SWD` low-level option, then roll back (below).

#### If the Mac cannot mount the SD card

macOS disk arbitration can hang (stale `/Volumes/KLIPPER*` mount points, `diskutil` timing out); a reboot fixes it. Alternative: write the file from any Linux host without `sudo` using a throwaway container (done from `nuc5.lan`; `jan` is in the `docker` group). The card must already be FAT32:

```sh
scp out/klipper.bin jan@nuc5.lan:/tmp/e121926a.bin
ssh jan@nuc5.lan 'lsblk -o NAME,SIZE,LABEL,TRAN'    # find the card, here /dev/mmcblk0p1
ssh jan@nuc5.lan 'docker run --rm --device /dev/mmcblk0p1 --cap-add SYS_ADMIN --security-opt apparmor=unconfined \
  -v /tmp/e121926a.bin:/src/e121926a.bin:ro debian:bookworm-slim sh -c \
  "mkdir -p /mnt/sd && mount -t vfat /dev/mmcblk0p1 /mnt/sd && cp /src/e121926a.bin /mnt/sd/ && sync \
   && sha256sum /mnt/sd/e121926a.bin && umount /mnt/sd"'
```

Compare the printed checksum with `shasum -a 256 out/klipper.bin`.

### First boot checks

Open `http://pi3two.lan` (Fluidd) and use its console. Keep a hand near the power switch until homing works. Nothing below heats or moves the printer unless stated.

1. **Temperatures**: hotend and bed must show room temperature (about 18-25 °C). A reading of 0 or the maximum means a wrong sensor or loose connector: do not heat.
2. **Endstops**: run `QUERY_ENDSTOPS`. It reads the limit switches and prints e.g. `x:open y:open z:open`. Move X and Y away from their switches first, check both read `open`, then hold each switch pressed and run it again: that axis must read `TRIGGERED`. If a switch reads inverted, toggle the `!` before its `endstop_pin` (`^PA5` for X, `^PA6` for Y); if it never changes, check the connector. Z has no switch: it homes with the CR Touch (`probe:z_virtual_endstop`), so ignore its value here. Do not run `G28` until X and Y pass.
3. **CR Touch**: `BLTOUCH_DEBUG COMMAND=pin_down`, then `pin_up`, then `QUERY_PROBE`.
4. **Homing**: with an empty bed run `G28` (moves to X160 Y120 first, see `[safe_z_home]`). If an axis runs the wrong way or does not stop, power off and toggle the `!` on its `dir_pin`.
5. **PID tuning** (the values in `printer.cfg` are upstream defaults; part-cooling fan off, stay next to the printer): `PID_CALIBRATE HEATER=extruder TARGET=240` and `PID_CALIBRATE HEATER=heater_bed TARGET=80` (PETG; extruder `max_temp` is 250), each followed by `SAVE_CONFIG`.
6. **Manual bed levelling**: level the bed with the knobs once (paper test at the four corners). The Bed Mesh only compensates small tilt.
7. **Z offset** (hot, PETG): heat the bed to 80 °C (`M190 S80`), `G28`, `PROBE_CALIBRATE`, adjust with `TESTZ Z=-0.1` / `TESTZ Z=+0.1` until a sheet of paper drags slightly under the nozzle, then `ACCEPT` and `SAVE_CONFIG`. The paper test gave 1.3, but PETG first layers on textured PEI only improved once `z_offset` was raised to 1.95 (higher = nozzle closer to the bed; edit the `z_offset` line in the `SAVE_CONFIG` block of `printer.cfg`, then `make restart`). Fine-tune a print live with the Fluidd Z-offset (babystep) control, then `Z_OFFSET_APPLY_PROBE` and `SAVE_CONFIG`.
8. **Extruder `rotation_distance`** (nozzle at 240 °C, twice; upstream 34.406 fed 91 mm per 100 mm on this printer): mark the filament 120 mm above the extruder entry, run `G1 E100 F60` (preceded by `M83`), measure the mark's remaining distance. `new = 34.406 × (120 - remaining) / 100`; edit `rotation_distance` in `[extruder]` once the two runs agree.

`SAVE_CONFIG` appends an `#*# <---------------------- SAVE_CONFIG ---------------------->` block to `printer.cfg` on the Pi. The next Config Sync would overwrite it, so copy it back into the repo first:

```sh
rsync -av pi@pi3two.lan:/home/pi/my-prind/config/printer.cfg config/printer.cfg
git diff config/printer.cfg
```

### Cura G-code

`START_PRINT` heats, homes, probes a fresh Bed Mesh (never stored) and draws a prime line; `END_PRINT` heats off, retracts, lifts and parks. Replace the Marlin-only `G29`/`M500` start/end G-code in Cura (Machine Settings) with the following; the original is saved in [`docs/cura-marlin-gcode.md`](docs/cura-marlin-gcode.md):

```
START_PRINT BED_TEMP={material_bed_temperature_layer_0} EXTRUDER_TEMP={material_print_temperature_layer_0}
```

```
END_PRINT
```

PETG profile in Cura: nozzle 235-245 °C (first layer 240 °C), bed 90 °C (first layer 90 °C; the PID and Z offset were tuned at 80 °C), fan 20-40 % (first layer 0 %), print speed 40-60 mm/s. Fan and speed are slicer settings; `max_velocity: 150` in `printer.cfg` is only the upper limit. `START_PRINT` defaults to 90 °C / 240 °C if called without parameters.

Status 2026-12-21: firmware flashed, stack running, homing works. Calibrated for PETG: extruder and bed PID, hot Z offset (paper test 1.3, then raised to 1.95 in 0.1 mm steps from first-layer prints on textured PEI, bed 90 °C), Bed Mesh check (0.26 mm spread), `rotation_distance` (31.309, verified: 101 mm fed for 100 mm commanded). Still open: pasting the G-code above into Cura, first test print.

### Designing 3D prints

Parametric models for this printer are designed in the [`my-sculta`](https://github.com/janvda/my-sculta) repository (a catalog built with [Sculta](https://github.com/wrong-nebula/sculta)). It compiles each model and variant to STL, STEP, 3MF and GLB; load the STL or 3MF into Cura and slice as described in [Cura G-code](#cura-g-code). Keep models within the 220 x 220 mm print volume (`position_max` in `config/printer.cfg`).

### Troubleshooting

- **Lost communication with MCU (`urb stopped: -32`)**: See [`docs/troubleshooting-mcu-disconnect.md`](docs/troubleshooting-mcu-disconnect.md) for root causes (5V USB backpowering, EMI) and hardware fixes (tape 5V pin, cable shielding, ferrite beads).

### Disk space on pi3two

The Pi's SD card is only 8 GB, so never pull `mkuf/klipper:latest-tools` (~7 GB) there. The stack itself needs roughly 1.5 GB. If an interrupted pull leaves orphaned layers, `docker system prune -af && docker builder prune -af` over the `pi3two` context releases them after a few seconds. `sudo` needs a password on the Pi, so OS-level cleanup (apt cache, locales) must be done on the Pi itself.

### Rollback to Marlin

Download the original Creality firmware for the V4.2.2 board / Ender-3 V2 Neo from [Creality's downloads](https://www.creality.com/download), copy the `.bin` to the SD card (a new file name) and power on. Do not commit the `.bin`. Then use the `my-octoprint` repository for OctoPrint.


## Supported Applications
<details>
<summary>Click to expand</summary>

|   |Name|Image source|Docs|
|:---:|------|--------------|---|
|<img src="https://raw.githubusercontent.com/Klipper3d/klipper/master/docs/img/klipper-logo.png" width=30px>|[Klipper](https://github.com/Klipper3d/klipper)|prind @ [docker/klipper](docker/klipper)|[Getting Started](#getting-started)|
|<img src="https://avatars.githubusercontent.com/u/9563098?v=4" width=30px>|[Moonraker](https://github.com/Arksine/moonraker)|prind @ [docker/moonraker](docker/moonraker)|[Getting Started](#getting-started)|
|<img src="https://raw.githubusercontent.com/mainsail-crew/docs/master/assets/img/logo.png" width=30px>|[Mainsail](https://github.com/mainsail-crew/mainsail)|`upstream`|[Starting the Stack](#starting-the-stack)|
|<img src="https://raw.githubusercontent.com/fluidd-core/fluidd/develop/docs/assets/images/logo.svg" width=30px>|[Fluidd](https://github.com/fluidd-core/fluidd)|`upstream`|[Starting the Stack](#starting-the-stack)|
|<img src="https://github.com/OctoPrint/OctoPrint/blob/main/docs/images/octoprint-logo.png?raw=true" width=30px>|[Octoprint](https://github.com/OctoPrint/OctoPrint)|`upstream`|[Starting the Stack](#starting-the-stack)|
|<img src="https://avatars.githubusercontent.com/u/91093001?s=200&v=4" width=30px>|[KlipperScreen](https://github.com/KlipperScreen/KlipperScreen)|prind @ [docker/klipperscreen](docker/klipperscreen)|[Additional Profiles](#klipperscreen)|
|<img src="https://avatars.githubusercontent.com/u/52351624?s=48&v=4" width=30px>|[moonraker-telegram-bot](https://github.com/nlef/moonraker-telegram-bot)|`upstream`|[Additional Profiles](#moonraker-telegram-bot)|
|<img src="https://github.com/Clon1998/mobileraker/blob/master/assets/icon/ic_launcher_foreground.png?raw=true" width=30px>|[mobileraker_companion](https://github.com/Clon1998/mobileraker_companion)|`upstream`|[Additional Profiles](#mobileraker_companion)|
|<img src="https://avatars.githubusercontent.com/u/46323662?s=200&v=4" width=30px>|[moonraker-obico](https://github.com/TheSpaghettiDetective/moonraker-obico)|`upstream`|[Additional Profiles](#moonraker-obico)|
|<img src="https://raw.githubusercontent.com/Donkie/Spoolman/master/client/icons/spoolman.svg" width=30px>|[Spoolman](https://github.com/Donkie/Spoolman)|`upstream`|[Additional Profiles](#spoolman)|
|<img src="https://avatars.githubusercontent.com/u/41749659?s=200&v=4" width=30px>|[µStreamer](https://github.com/pikvm/ustreamer)|prind @ [docker/ustreamer](docker/ustreamer)|[Add your Configuration](#add-your-configuration-to-docker-composeoverrideyaml)<br>[Multiple Webcams](https://github.com/mkuf/prind?tab=readme-ov-file#multiple-webcams)|
|<img src="https://octoeverywhere.com/img/logo/logo_maskable.svg" width=30px>|[OctoEverywhere](https://octoeverywhere.com)|`upstream`|[Additional Profiles](#octoeverywhere)|
|<img src="https://raw.githubusercontent.com/ssendev/LaserWeb4/refs/heads/v4.1/src/favicon.ico" width=30px>|[LaserWeb4](https://laserweb.yurl.ch/)|prind @ [docker/laserweb](docker/laserweb)|[Additional Profiles](#laserweb)|

</details>

## Getting started
This guide requires _Docker_ and _Docker Compose v2_ on your machine.  
Follow the official guides to install and set them up:

* [Install Docker on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)
* [Install Docker Compose v2](https://docs.docker.com/compose/cli-command/#installing-compose-v2)

Clone this repository onto your Docker host using Git:
```bash
git clone https://github.com/mkuf/prind
```

Install the `prind-tools` helper script.
```bash
cd prind

cat <<EOF | sudo install /dev/stdin /usr/local/bin/prind-tools
#!/bin/sh
docker compose -f $(pwd)/docker-compose.extra.tools.yaml run --rm tools "\$@"
EOF
```

Unless otherwise specified, all commands mentioned in the documentation should be run from the root of the repository.

### Build the MCU Code
Before using Klipper, you'll have to build and flash the microcontroller-code for your printers mainboard.  
This can be done in a container by calling the build commands via `prind-tools`.  
Follow the Instructions on finding your printer, building and flashing the microcontroller found in the [Klipper Docs](https://www.klipper3d.org/Installation.html#building-and-flashing-the-micro-controller).  

Adapted from the official Docs, a generic Build would look like this.
```bash
prind-tools "make menuconfig"
prind-tools "make"
prind-tools "make flash FLASH_DEVICE=/dev/serial/by-id/<my printer>"
```

If your Board can be flashed via SD-Card, you can also use the `flash-sdcard.sh` script provided by klipper

```bash
prind-tools "scripts/flash-sdcard.sh <device> <board>"
```

If no official flash method is available, you can retrieve the `klipper.bin` from the `out` directory that is created by `make` and Follow your boards instructions on how to proceed with flashing.

### Add your Configuration to docker-compose.override.yaml
Locate the `webcam` Service within `docker-compose.override.yaml` and update the `device` Section with the Device Name of your Webcam.  
In this example, the Webcam is using device `/dev/video0`. Do not edit any other lines.
```yaml
  webcam:
    <<: *ustreamer-svc
    devices:
      - /dev/video0:/dev/webcam
    labels:
      - "traefik.enable=true"
      - "traefik.http.services.webcam.loadbalancer.server.port=8080"
      - "traefik.http.routers.webcam.rule=PathPrefix(`/webcam`)"
      - "traefik.http.routers.webcam.entrypoints=web"
      - "traefik.http.middlewares.webcam.stripprefix.prefixes=/webcam"
      - "traefik.http.routers.webcam.middlewares=webcam"
```

### Configuring Klipper/Moonraker
All Runtime Configs are stored within `config` of this Repo.  
* Update `config/printer.cfg` with your Klipper config, set the serial device and make sure to not remove the existing Macros as they are required by fluidd/mainsail. See [Klipper3d Docs](https://www.klipper3d.org/Config_Reference.html) for Reference
* Make sure to update `cors_domains` and `trusted_clients` within `moonraker.cfg` to secure your moonraker api from unwanted access. See [Moonraker Docs](https://moonraker.readthedocs.io/en/latest/configuration/) for Reference

### Starting the stack
There are currently 3 frontend Profiles to choose from, depending on the Web Frontend you'd like to use.
* fluidd
* mainsail
* octoprint (w/o moonraker)

Starting the stack comes down to:
```
docker compose --profile <profile> up -d
```
e.g.
```
docker compose --profile fluidd up -d
```

Switching between profiles requires the whole stack to be torn down before starting another Frontend.  
Running two Frontends at the same time is currently not supported behind a proxy.
Switching from fluidd to mainsail would look like this: 
```
docker compose --profile fluidd down
docker compose --profile mainsail up -d
```

### Additional Profiles
Docker compose allows for multiple profiles to be started at once.  
You may combine any of the above frontend profiles with any number of the following additional profiles.  

Be sure to always use the same set of profiles when updating the stack, otherwise services may be orphaned or the stack is behaving in an unpredictable way. 

#### hostmcu
The `hostmcu` profile enables you to use your host as secondary mcu for klipper.  
See the [Klipper Docs](https://www.klipper3d.org/RPi_microcontroller.html) for more information on this Topic.

Uncomment the following lines in `printer.cfg`
```
[mcu host]
serial: /opt/printer_data/run/klipper_host_mcu.tty
```
then start the stack with

```
docker compose --profile mainsail --profile hostmcu up -d
```

After the hostmcu container is started, you may check for available gpio chips with

```
docker compose exec -it hostmcu gpiodetect
```

and check the pin number and pin availability with

```
docker compose exec -it hostmcu gpioinfo
```

#### KlipperScreen
[KlipperScreen by jordanruthe](https://github.com/jordanruthe/KlipperScreen) can be enabled via the `klipperscreen` Profile.  

It requires a X11 Server on your machine that the Container can connect to.  
Locate the setup Script for X11 within `scripts/` and run it from the root directory of this repository as user root.
It creates a User, installs and configures X11 and creates a Systemd Service for xinit.
```
cd prind/
./scripts/setup-X11.sh
```

The Prind Logo should now be displayed on your screen.  
If this is not the case, check the scripts output for errors.  
Otherwise, proceed to start/update the Stack.

```
docker compose --profile fluidd --profile klipperscreen up -d
```

#### Moonraker-Telegram-Bot
[moonraker-telegram-bot by nlef](https://github.com/nlef/moonraker-telegram-bot) can be enabled via the `moonraker-telegram-bot` Profile  

Add your `bot_token` and `chat_id` to `config/telegram.conf`.  
See the [configuration reference](https://github.com/nlef/moonraker-telegram-bot/wiki/Sample-config) for further configuration Options.

```
docker compose --profile mainsail --profile moonraker-telegram-bot up -d
```

#### mobileraker_companion
[mobileraker_companion by Clon1998](https://github.com/Clon1998/mobileraker_companion) can be enabled via the `mobileraker_companion` Profile.

The default configuration provided with this repository contains everything needed to start the service and receive notifications via the [Mobileraker App](https://github.com/Clon1998/mobileraker). See the [configuration reference](https://github.com/Clon1998/mobileraker_companion#companion---config) for further configuration Options.

```
docker compose --profile mainsail --profile mobileraker_companion up -d
```

#### moonraker-obico
> This profile is incompatible with OctoPrint, choose Fluidd or Mainsail instead.

[moonraker-obico by TheSpaghettiDetective](https://github.com/TheSpaghettiDetective/moonraker-obico) can be enabled via the `moonraker-obico` Profile.  

The default configuration provided with this repository contains everything needed to access the webcam and use the tunnel with obico Cloud. This requires an account at https://obico.io.  
If you use a self hosted instance of [obico-server](https://github.com/TheSpaghettiDetective/obico-server), you'll have to change the `[server].url` at `config/moonraker-obico.cfg`.  

For further configuration options, see the [Official Documentation](https://www.obico.io/docs/user-guides/moonraker-obico/config/).

Follow these steps to link your printer and start the profile:

1. Add a new `Klipper`-Type Printer via the Webinterface
2. Klick `Next` when prompted to *Install Obico for Klipper*, not executing the shown Commands
3. Change to the root of the prind repository and start the linking process
```bash
docker compose -f docker-compose.extra.link-obico.yaml run --rm link-obico
```
4. Enter the *6-digit verification code*
5. Check if `[server].auth_token` is set in `config/mooonraker-obico.cfg`
6. Start the stack
```bash
docker compose --profile mainsail --profile moonraker-obico up -d
```

#### Spoolman
[Spoolman by Donkie](https://github.com/Donkie/Spoolman) can be enabled via the `spoolman` Profile.  

Uncomment the spoolman section in `moonraker.conf` and add your printers Hostname or IP to the server URL.  
The stack can then be started by specifying the `spoolman` profile. 
```bash
docker compose --profile fluidd --profile spoolman up -d
```

Navigate to `http://<yourprinter>/spoolman` to access the spool manager webinterface.

#### octoeverywhere
[OctoEverywhere](https://octoeverywhere.com) can be enabled via the `octoeverywhere` Profile.

Add your Printers IP address to `docker-compose.override.yaml` like so, then start the stack.
```yaml
services:
  octoeverywhere:
    environment:
      PRINTER_IP: 10.0.0.11
```
```
docker compose --profile mainsail --profile octoeverywhere up -d
```

After the stack has started, get the logs of the octoeverywhere service to retrieve the code to link your printer.

```
docker compose logs octoeverywhere
```

#### laserweb

[LaserWeb4](https://laserweb.yurl.ch/) can be enabled via the `laserweb` Profile. The image is based on [a fork](https://github.com/ssendev/LaserWeb4) which includes support for connecting to Moonraker.

```
docker compose --profile fluidd --profile laserweb up -d
```

After the stack has started, navigate to `http://<yourprinter>/laserweb/`.  
In the `Comms` tab, select `SERVER: Moonraker`, add your Printers IP Address as `SERVER IP` and click `Connect`

## Updating
Images are built daily and tagged with `latest` and the [git description](https://git-scm.com/docs/git-describe#_examples) of the remote repo. 
Example: 

* `mkuf/klipper:latest`
* `mkuf/klipper:v0.12.0-114-ga77d0790`

The `latest` Tag will point to a new Image within 24h.  
The descriptive Tag `v0.12.0-114-ga77d0790` will remain and refers to [Klipper3d/klipper:v0.12.0-114-ga77d0790](https://github.com/Klipper3d/klipper/commit/a77d07907fdfcd76f7175231caee170db205ff04)

Updating can be handled via docker-compose.  
docker-compose.yaml uses latest tags for all Images contained in this Repository.  
Compose will download all current Images and replace them when starting the stack again.  
Make sure to include _all_ profiles that you specified at stack startup when pulling images.  
```
docker compose --profile <profile> pull
docker compose --profile <profile> up -d
``` 

## Advanced Topics
### Device permissions
Adjusting permissions for devices connected to your host may become necessary, especially if you're using a non-Debian-based distribution with varying numerical group IDs.  

You can accomplish this by crafting a udev rule tailored to your specific device on your host system. Refer to your operating system's manual for instructions on configuring udev rules.  

Typically, this involves creating a `*.rules` file within `/etc/udev/rules.d` and appending a single line to it.  
Consult the table below for the appropriate rule corresponding to your device type. Ensure to include your device's specific `idVendor` and `idProduct`, which can be identified using the `lsusb` command.

| Device Type | Group Name | GID  | Udev Rule                                                                                            |
|-------------|------------|------|------------------------------------------------------------------------------------------------------|
| Serial Port | `dialout`  | `20` | `ACTION=="add",SUBSYSTEM=="tty",ATTRS{idVendor}=="0000",ATTRS{idProduct}=="0000",GROUP="20"`         |
| Webcam      | `video`    | `44` | `ACTION=="add",SUBSYSTEM=="video4linux",ATTRS{idVendor}=="0000",ATTRS{idProduct}=="0000",GROUP="44"` |

### Input Shaper Calibration
Using input shaper requires an accelerometer.  
If you choose to connect this to your hosts GPIO pins, make sure to enable the `hostmcu` profile described in the `Additional Profiles` section above.

Follow the Docs on [Measuring Resonances](https://www.klipper3d.org/Measuring_Resonances.html), to set up your Printer.  

After running `TEST_RESONANCES` or `SHAPER_CALIBRATE`, Klipper generates csv output in /tmp. To further analyze this data, it has to be extracted from the running klipper container.
```
mkdir ./resonances

docker compose exec klipper ls /tmp
  resonances_x_20220708_124515.csv  resonances_y_20220708_125150.csv

docker compose cp klipper:/tmp/resonances_x_20220708_124515.csv ./resonances/
docker compose cp klipper:/tmp/resonances_y_20220708_125150.csv ./resonances/
```

To analyze the generated files, call `calibrate_shaper.py` via `prind-tools`
```
prind-tools "scripts/calibrate_shaper.py resonances/resonances_x_20220708_124515.csv -o resonances/cal_x.png"
  [...]
  Recommended shaper is ei @ 90.2 Hz

prind-tools "scripts/calibrate_shaper.py resonances/resonances_y_20220708_125150.csv -o resonances/cal_y.png"
  [...]
  Recommended shaper is mzv @ 48.2 Hz
```

### Use CANBUS
CAN Devices are network devices in the Hosts network namespace. Granting access for containers requires running them in host network mode.  
Add the following snippet to your `docker-compose.override.yaml` and restart the stack.  
Any further configuration has to be done in klipper, see the [official Klipper Docs](https://www.klipper3d.org/CANBUS.html)
```yaml
services:
  klipper:
    network_mode: host
```


### Change Execution Options
The Entrypoint for all Docker Images within this Repo are the actual Applications, which are run at container execution time.  
This makes it possible to set command line Arguments for the Apps as Docker Command.  
Within docker-compose.yaml commands are already set, you may override them within `docker-compose.override.yaml` to fit your needs. 
Example from service Klipper:
```yaml
  command:
    - "-I"
    - "run/klipper.tty"
    - "-a"
    - "run/klipper.sock"
    - "cfg/printer.cfg"
```

### Multiple Webcams
The Ustreamer Service is already templated to be easily reused for multi-webcam Setups.  
To add a new Ustreamer Service, simply add the following snippet to `docker-compose.override.yaml`.  
Notice, that all service names, container names and traefik labels need to be unique while the right side of the passed Device (`:/dev/webcam`) always stays the same.
Hence replace webcam2 with webcam3 and so on for every webcam you add and update the physical device that gets passed to the container.
```yaml
  webcam2:
    <<: *ustreamer-svc
    devices:
      - /dev/video1:/dev/webcam
    labels:
      org.prind.service: webcam2
      traefik.enable: true
      traefik.http.services.webcam2.loadbalancer.server.port: 8080
      traefik.http.routers.webcam2.rule: PathPrefix(`/webcam2`)
      traefik.http.routers.webcam2.entrypoints: web
      traefik.http.middlewares.webcam2.stripprefix.prefixes: /webcam2
      traefik.http.routers.webcam2.middlewares: webcam2
```

### Building Docker images locally
If you'd like to customize the provided Docker Images, you may edit the Dockerfiles within the `docker/<service>` Directory.  
Images are build in multiple stages, the final stage is called `run`. Based on this, you can update Service definitions within `docker-compose.override.yaml` to build Images locally.

Example: Build Moonraker  
Update the `image:` name and add a `build` config:
```yaml
  moonraker:
    image: moonraker:latest
    build:
      context: docker/moonraker
      target: run
```

### Healthchecks
The Klipper, Moonraker, and Ustreamer images include scripts to monitor the overall health of the application. By default, health checks are **disabled** to avoid high CPU usage, which can cause unwanted behavior on low-powered machines.

In tests, container CPU usage **doubled** when health checks were performed every 30 seconds and increased **sixfold** when performed every 5 seconds.

To enable health checks, you can add them to your docker-compose.override.yaml file. Refer to the [Compose file documentation]((https://docs.docker.com/reference/compose-file/services/#healthcheck)) for guidance on customizing these checks.

```yaml
services:
  klipper:
    healthcheck:
      test: ["python3", "/opt/health.py"]
      interval: 30s
  moonraker:
    healthcheck:
      test: ["bash", "/opt/health.sh"]
      interval: 30s
  webcam:
    healthcheck:
      test: ["bash", "/opt/health.sh"]
      interval: 30s
```

### Enable Mainsail remoteMode
In case Moonraker is not situated on the same Host as Mainsail, you'll have to enable remoteMode in Mainsail to set up a remote Printer. This mirrors the behaviour of https://my.mainsail.xyz.

1. Create `config/mainsail.json` with the following Contents
```json
{
    "remoteMode":true
}
```
2. Add the newly created File as a Volume to the mainsail Service
```yaml
  mainsail:
    volumes:
      - ./config/mainsail.json:/usr/share/nginx/html/config.json
```

### Debugging the Stack
Debugging the Stack without printer hardware is challenging, as klipper requires a mcu to operate.  
For this purpose, you can build a service that emulates a mcu with simulavr, as suggested by the [Klipper Docs](https://github.com/Klipper3d/klipper/blob/master/docs/Debugging.md).  

> [!WARNING]
> Simulavr is built in debug mode by default and requires good single core performance of your host CPU.  
> If you're encountering timeouts in the klippy logs, you can try to set a compiler flag to optimize the build  
>
> In `docker/klipper/Dockerfile` uncomment the following instruction and rebuild the image  
>
> `ENV CXXFLAGS="-O2"`
>

The simulavr Image is part of the Dockerfile for Klipper but is not pushed to any registry, so it needs to be built when needed.  

Locate the `docker-compose.extra.simulavr.yaml` in the repository and set the `VERSION` Build-Arg to any Git Reference from [Klipper3d/klipper](https://github.com/Klipper3d) that you would like the mcu code to be compatible with. 

This example builds the mcu code from [Klipper3d/klipper:d75154d](https://github.com/Klipper3d/klipper/commit/d75154d695efb1338cbfff061d226c4f384d127b)
```yaml
    build:
      context: docker/klipper
      target: build-simulavr
      args: 
        VERSION: d75154d695efb1338cbfff061d226c4f384d127b
```

Then start the Stack
```
docker compose \
  --profile mainsail \
  -f docker-compose.yaml \
  -f docker-compose.extra.simulavr.yaml \
  up -d
```
