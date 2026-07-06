# DevOps Sandbox Implementation Plan

## Goal
Build a self-service platform that can create isolated temporary environments, deploy a demo app into them, monitor health, simulate outages, and destroy environments automatically or on demand.

## What was implemented

- `platform/create_env.sh`
  - Generates a unique environment ID
  - Creates a dedicated Docker network
  - Launches a sample FastApi app container with `sandbox.env=$ENV_ID`
  - Creates a dynamic Nginx route in `nginx/conf.d/$ENV_ID.conf`
  - Reloads the Nginx container
  - Starts a background log shipper to write `logs/$ENV_ID/app.log`
  - Writes atomic JSON state to `envs/$ENV_ID.json`

- `platform/destroy_env.sh`
  - Stops and removes all containers with label `sandbox.env=$ENV_ID`
  - Disconnects Nginx from the env network and removes that network
  - Removes the dynamic Nginx config and reloads Nginx
  - Archives runtime logs to `logs/archived/$ENV_ID/`
  - Deletes the state file

- `platform/cleanup_daemon.sh`
  - Polls every 60 seconds
  - Expires environments when `created_at + ttl` passes
  - Logs cleanup actions to `logs/cleanup.log`

- `monitor/health_poller.py`
  - Polls every active env’s `/health` route every 30 seconds
  - Writes timestamp, HTTP status, and latency to `logs/$ENV_ID/health.log`
  - Marks env `degraded` after 3 consecutive failures

- `platform/simulate_outage.sh`
  - Supports `crash`, `pause`, `network`, `recover`, and `stress`
  - Guards against running against control containers
  - Uses Docker CLI operations to simulate outages and recoveries

- `platform/api.py`
  - Lightweight FastApi control API with required endpoints:
    - `POST /envs`
    - `GET /envs`
    - `DELETE /envs/:id`
    - `GET /envs/:id/logs`
    - `GET /envs/:id/health`
    - `POST /envs/:id/outage`

- `Makefile`
  - `make up`
  - `make down`
  - `make create`
  - `make destroy ENV=...`
  - `make logs ENV=...`
  - `make health`
  - `make simulate ENV=... MODE=...`
  - `make clean`

- `README.md`
  - Setup instructions
  - Architecture diagram
  - Full demo walkthrough
  - Limitations and runtime notes

## Directory structure

- `platform/` - lifecycle scripts, API, demo app, Dockerfile
- `nginx/` - base config and dynamic `conf.d/`
- `monitor/` - health poller
- `envs/` - active environment state files (gitignored)
- `logs/` - runtime logs and archives (gitignored)

## Next steps after implementation

- Run `make up`
- Create an environment with `make create`
- Visit the printed env URL
- Use `make health` to inspect environment health
- Simulate an outage with `make simulate ENV=<id> MODE=crash`
- Recover with `make simulate ENV=<id> MODE=recover`
- Let the cleanup daemon expire the env after TTL or destroy it manually with `make destroy ENV=<id>`
