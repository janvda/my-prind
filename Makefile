## Deploys the Klipper Stack from the MacBook to pi3two through the remote docker context.
## Config Sync is mandatory before up, see docs/adr/0002-deploy-via-docker-context-with-rsynced-config.md

DOCKER_CONTEXT=pi3two
PI_HOST=pi@pi3two.lan
PI_DIR=/home/pi/my-prind
PROFILE?=fluidd

current_docker_context:=$(shell docker context ls --format '{{.Name}} {{.Current}}' | awk '$$2=="true"{print $$1}')

ifneq ($(current_docker_context),$(DOCKER_CONTEXT))
  $(error Current docker context '$(current_docker_context)' is not '$(DOCKER_CONTEXT)', run: docker context use $(DOCKER_CONTEXT))
endif

COMPOSE=docker compose --profile $(PROFILE)

default:
	@echo "usage: make [sync|config|pull|up|down|restart|ps|logs|klippy-log|webcam-check|open]   (PROFILE=$(PROFILE))"

## Config Sync: copy the Config Directory and compose files to the Pi
sync:
	ssh $(PI_HOST) mkdir -p $(PI_DIR)
	rsync -av --delete --exclude='telegram.conf' --exclude='moonraker-obico.cfg' config/ $(PI_HOST):$(PI_DIR)/config/

config:
	$(COMPOSE) config -q

pull:
	$(COMPOSE) pull

up: sync config
	$(COMPOSE) up -d

down:
	$(COMPOSE) down

restart: sync
	$(COMPOSE) restart klipper moonraker

ps logs:
	$(COMPOSE) $@

## klipper and moonraker use logging driver none, read the log file from the log volume
klippy-log:
	$(COMPOSE) exec klipper tail -n 100 /opt/printer_data/logs/klippy.log

## read-only camera check: streamer state must report ok and source online, snapshot must be HTTP 200
webcam-check:
	curl -sf -m 10 http://pi3two.lan/webcam/state
	@echo
	curl -sf -m 10 -o /tmp/webcam.jpg -w "snapshot: %{http_code} %{size_download} bytes -> /tmp/webcam.jpg\n" http://pi3two.lan/webcam/snapshot

open:
	open http://pi3two.lan

.PHONY: default sync config pull up down restart ps logs klippy-log webcam-check open
