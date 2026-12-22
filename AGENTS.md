# AGENTS.md

This file provides guidance to agents when working with code in this repository.

## Scope
Personal fork of [mkuf/prind](https://github.com/mkuf/prind): Klipper/Moonraker stack in Docker on a Raspberry Pi ("pi3two") wired to an Ender-3 V2 Neo (V4.2.2 board). There is no application code or unit tests; the work is compose files, Klipper/Moonraker config and Dockerfiles.

## Deployment (overrides the "run on the Pi" commands below)
Run everything from the MacBook with the `pi3two` docker context active, via `make up|restart|down|ps|logs|klippy-log` (see `Makefile`; it refuses to run on any other context, and does not switch contexts for you: do not run `docker context use` without asking, the user may be on another context on purpose). Remote contexts resolve `./config` on the Mac, so `make` rsyncs `config/` to `/home/pi/my-prind` and `docker-compose.override.yaml` points klipper/moonraker/init at that path (ADR 0002). Never run plain `docker compose up`, and never edit config on the Pi. Domain terms are in `GLOSSARY.md`, decisions in `docs/adr/`.

`make up|restart` run `rsync --delete`: a `SAVE_CONFIG` block written by Klipper into `printer.cfg` on the Pi (Z offset, PID, bed mesh) is lost unless first copied back with `rsync -av pi@pi3two.lan:/home/pi/my-prind/config/printer.cfg config/printer.cfg`. Check the Pi's copy before every sync.

## Environment facts (verified 2026-12-19)
- pi3two: Debian 13 (trixie) aarch64, Pi 3B with 904 MB RAM, 8 GB SD card (about 2.7 GB free with the stack running), wlan0 only (`192.168.2.0/24`), user `pi` has no passwordless `sudo`. Never pull `mkuf/klipper:latest-tools` (~7 GB) there; an interrupted pull can fill the card (`docker system prune -af && docker builder prune -af` reclaims it).
- MCU firmware is built on the Mac in the Lima VM (`limactl start default`, docker context `colima`; no `colima` binary installed). Lima mounts host paths read-only, so feed `config/build.config` through stdin and `docker cp` the result out (README "Build the MCU firmware").
- Mac disk arbitration can hang on bad SD cards (stuck `ls`/`diskutil`, stale `/Volumes/KLIPPER*` mount points); only a reboot clears it. When touching removable media: use `diskutil list external physical` only, never `ls` an unknown volume, confirm the disk identifier with the user before any erase. `nuc5.lan` (user `jan`, docker group, no sudo) can write the SD card through a throwaway container.
- The webcam `/dev/video0` is the USB camera; the other `/dev/video*` nodes are the Pi's codec/ISP.

## Commands
- Start (exactly one frontend profile): `make up` (= `docker compose --profile fluidd up -d` after Config Sync; switch with `PROFILE=mainsail`)
- Always pass the SAME `--profile` set to `up`, `pull`, `down`, `logs`; otherwise services get orphaned. Switching frontends requires `down` first (all frontends claim traefik `PathPrefix(/)`).
- Update: `docker compose --profile <p> pull && docker compose --profile <p> up -d`
- Validate compose: `docker compose --profile fluidd config -q`
- Lint (CI = reviewdog yamllint on PRs): `yamllint .` using `.yamllint.yaml` (line-length 180, no `---` document start)
- Logs: `docker compose logs -f klipper moonraker` (both use `logging: driver: none`, so use `printer_data/logs` volume files, e.g. `docker compose exec klipper tail -f /opt/printer_data/logs/klippy.log`)
- Klipper restart after `config/printer.cfg` edit: use the UI's FIRMWARE_RESTART, or `docker compose restart klipper`
- MCU build/flash: NOT via `docker-compose.extra.tools.yaml` (its `./config`, `./out` bind mounts break on remote contexts, and `make flash` does not apply to this board). Build per README "Build the MCU firmware", flash by SD card per README "Flash the board". Verify success with `make klippy-log` (`Loaded MCU 'mcu' 143 commands (v0.14.0-...`) and `curl http://pi3two.lan/printer/info` (`"state":"ready"`); the CH340 serial device exists with Marlin too, so it proves nothing.
- Image build script (CI only, multi-arch): `python scripts/build/build.py <app> --dry-run` (`<app>` = dir name in `docker/`)
- Debug bundle for issues: `./scripts/get-info.sh` (contains secrets; review before sharing)

## Project-specific gotchas
- `docker-compose.override.yaml` is auto-merged and is the ONLY place for personal changes (webcam device `/dev/video0:/dev/webcam`, healthchecks, host network for CAN). Do not edit `docker-compose.yaml` for local tweaks.
- Webcam service uses a YAML anchor `x-ustreamer-svc`; extra webcams need unique service name, traefik router/middleware names and `/webcamN` prefix, but the container-side device stays `/dev/webcam`.
- `config/` is mounted into containers and `chown`ed to uid/gid 1000 by the `init` service on every start. Don't change ownership by hand.
- `config/printer.cfg`: Ender-3 V2 Neo config based on Klipper's `printer-creality-ender3-v2-neo-2022.cfg`; `[mcu] serial` is the CH340 `/dev/serial/by-id/usb-1a86_USB_Serial-if00-port0`. `position_max` is 220 (X/Y) = Print Volume; velocities are conservative and PID values are upstream defaults (run PID_CALIBRATE). Z offset is empirical (paper test 1.3, raised to 1.95 from first-layer prints; higher = nozzle closer to the bed; re-check with the Fluidd babystep before changing it again); `START_PRINT`/`END_PRINT` exist and probe a fresh `BED_MESH_CALIBRATE` every print (no stored mesh); `[bed_mesh]` bounds are probe positions, limited by `x_offset`; Cura's Start/End G-code must be replaced per README "Cura G-code" (Marlin-only `G29`/`M500` are rejected by Klipper). Never run `G28`, heat or move the printer without the user present; read-only checks go through `curl "http://pi3two.lan/printer/objects/query?..."`. Keep the `PAUSE`/`RESUME`/`CANCEL_PRINT` macros and `[virtual_sdcard]`, `[display_status]`, `[pause_resume]` — Fluidd/Mainsail depend on them. Paths inside configs are container paths (`/opt/printer_data/...`), not host paths.
- Webcam is a 640x480-only USB camera (YUYV/Bayer, no MJPEG); the override uses `--format=YUYV --desired-fps=15`.
- `config/build.config` is the MCU build config (STM32F103, 28KiB bootloader, USART1 PA10/PA9 for the V4.2.2/GD32F303 board). Build/flash steps are in README ("My setup"); flashing is via SD card, not `make flash`.
- `config/moonraker.conf` trusts only `192.168.2.0/24`, `172.16.0.0/12` (docker bridges, traefik) and loopback; CORS is limited to `pi3two.lan`/`pi3two.local`. Do not reopen to `0.0.0.0/0`.
- If klippy reports `Lost communication with MCU 'mcu'` (seen once overnight with CH340 USB read errors in `dmesg`), `make restart` does not recover it: run a firmware restart (`curl -X POST http://pi3two.lan/printer/firmware_restart`) after the sync.
- `run` and `log` volumes are tmpfs: logs and sockets vanish on restart; `gcode` and `moonraker-db` persist.
- Containers are `privileged` with `/dev:/dev` mounted for serial access; the klipper image user is uid 1000 in groups `dialout`,`tty`.
- Images use `:latest` (built daily upstream by mkuf); pin a descriptive tag (e.g. `mkuf/klipper:v0.12.0-114-ga77d0790`) in the override file if an update breaks the printer.
- `custom/*.yaml` are unsupported examples with their own header comments; main README steps don't apply to them. `docker-compose.extra.*.yaml` are standalone files run with `-f`.
- `.gitignore` excludes `out`, `resonances`, `venv`, `klippy-env`, `*.tar.gz`; never commit `config/telegram.conf`/`moonraker-obico.cfg` tokens (`bot_token`, `auth_token`).

## Style
- YAML: 2-space indent, labels in map form (`traefik.enable: true`), `##` section comments, `org.prind.service: <name>` label on every service (used by `get-info.sh`).
- Klipper cfg: Jinja macros with `##### ... #####` comment blocks, 2-space indent in `gcode:` bodies.
- Dockerfiles: multi-stage with final runtime stage named `run`; non-root user uid/gid 1000. Security policy requires non-root containers and Red Hat registry base images for new custom images.
