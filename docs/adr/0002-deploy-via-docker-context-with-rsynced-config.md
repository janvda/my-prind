# Deploy from the MacBook via Docker context with an rsynced Config Directory

We decided to run `docker compose` on the MacBook against the remote `pi3two` Docker context, and to copy the Config Directory to `/home/pi/my-prind` on the Pi with `rsync` before each start. Running Compose on the Pi over ssh was rejected because every other pi3two workload is already driven from the Mac context.

A remote context resolves relative bind mounts such as `./config` on the MacBook, but the daemon looks for them on the Pi, where it silently creates empty root-owned directories. Klipper would then start without a `printer.cfg`. The override file therefore repoints every `./config` bind mount (including the `init` service's `.:/prind` mount) to the absolute path on the Pi.

## Consequences

- Every start goes through a Makefile target that checks the active context is `pi3two` and runs the Config Sync first; plain `docker compose up` would use stale or missing config.
- Config edited directly on the Pi is overwritten by the next Config Sync; the repository on the MacBook is the only source of truth.
- Upstream changes to bind-mount paths in `docker-compose.yaml` must be mirrored in the override file.
