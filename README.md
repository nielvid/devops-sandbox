# DevOps Sandbox Platform

A self-service mini temporary platform for short-lived isolated environments, app deployment, outage simulation, health monitoring, and automatic cleanup.

## Architecture

```
+-----------------+       +-----------------+       +------------------+
|   User / CI     |  <--  |   Nginx Proxy   |  <--  |  Env App Docker  |
|  (localhost)    |       |  (docker)       |       |  containers      |
+-----------------+       +-----------------+       +------------------+
         |                        ^                          ^
         v                        |                          |
+-----------------+       +-----------------+       +------------------+
|  Control API    |       |  per-env nginx  |       |  per-env docker   |
|  platform/api.py|       |  conf in nginx/ |       |  networks env-*/  |
+-----------------+       +-----------------+       +------------------+
         |                        |
         v                        v
+-----------------+       +-----------------+
| Cleanup daemon  |       | Health poller   |
| platform/cleanup_daemon.sh | monitor/health_poller.py |
+-----------------+       +-----------------+
```

## Features

- `make up` starts Nginx, API, cleanup daemon, and health poller
- `make create` creates an isolated environment with a dedicated Docker network
- `make destroy ENV=<id>` tears down containers, network, Nginx route, and archives logs
- `make simulate ENV=<id> MODE=<crash|pause|network|recover|stress>` triggers outages
- Health polling records status and latency every 30 seconds
- Automatic TTL expiry via `cleanup_daemon.sh`
- Control API with environment lifecycle and observations

## Prerequisites

- Linux VM with Docker installed
- Docker must be able to pull images from Docker Hub or a configured registry mirror
- Python 3.8+ installed
- `git` and `make`

## Setup

1. Clone the repository:
   ```bash
   git clone <repo-url> devops-sandbox
   cd devops-sandbox
   ```
2. Copy the sample environment file:
   ```bash
   cp .env.example .env
   ```
3. Install FastAPI dependencies for the control API:
   ```bash
   make deps
   ```
4. Start the platform:
   ```bash
   make up
   ```

## Quick Start

1. Create an environment:
   ```bash
   make create
   ```
   - Provide a name and TTL when prompted.
2. Visit the printed URL in your browser.
3. Check active environments:
   ```bash
   curl http://localhost:5001/envs
   ```
4. Tail app logs for an env:
   ```bash
   make logs ENV=env-xxxx
   ```

## Full Demo Walkthrough

### Create environment

```bash
make create
```

### Deploy and verify

- The environment is routed through Nginx at `http://localhost:8080/env/<env-id>/`
- Health is available at `http://localhost:8080/env/<env-id>/health`

### Check health status

```bash
make health
```

### Simulate outage

```bash
make simulate ENV=env-xxxx MODE=crash
```

### Observe recovery

- Health poller will detect failure and mark environment `degraded`
- Recover the environment:

```bash
make simulate ENV=env-xxxx MODE=recover
```

### Automatic cleanup

- The cleanup daemon checks env TTL every 60 seconds and destroys expired environments automatically.

## Control API

- `POST /envs` create env
- `GET /envs` list active envs
- `DELETE /envs/:id` destroy env
- `GET /envs/:id/logs` last 100 app log lines
- `GET /envs/:id/health` last 10 health results
- `POST /envs/:id/outage` trigger outage

## Notes

- All runtime state is stored under `envs/` and `logs/`
- Nginx configuration is generated dynamically under `nginx/conf.d/`
- Logs are archived to `logs/archived/<env-id>/` on destroy
- `.env` is excluded from git and holds runtime port configuration

## Known limitations

- The sample app is a simple FastAPI demo service.
- Crash recovery uses `docker restart` and may not preserve application state.
- The platform assumes a single Linux host and host-local port mapping.
