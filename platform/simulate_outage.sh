#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [ -f "$ROOT/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT/.env"
  set +a
fi

ENV_ID=""
MODE=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --env)
      ENV_ID="${2:-}"
      shift 2
      ;;
    --mode)
      MODE="${2:-}"
      shift 2
      ;;
    *)
      echo "Usage: $0 --env <env_id> --mode <crash|pause|network|recover|stress>"
      exit 1
      ;;
  esac
done

if [ -z "$ENV_ID" ] || [ -z "$MODE" ]; then
  echo "Usage: $0 --env <env_id> --mode <crash|pause|network|recover|stress>"
  exit 1
fi

if [[ "$ENV_ID" == "devops-sandbox-nginx" || "$ENV_ID" == "cleanup_daemon" || "$ENV_ID" == "monitor" ]]; then
  echo "Refusing to simulate outages against platform control containers."
  exit 1
fi

NETWORK="${ENV_ID}_net"
CONTAINER_ID="$(docker ps -aq --filter "label=sandbox.env=$ENV_ID" | head -n1)"
if [ -z "$CONTAINER_ID" ]; then
  echo "No container found for environment $ENV_ID"
  exit 1
fi

echo "Simulating $MODE on $ENV_ID"
case "$MODE" in
  crash)
    docker kill "$CONTAINER_ID" >/dev/null 2>&1 || true
    ;;
  pause)
    docker pause "$CONTAINER_ID"
    ;;
  network)
    docker network disconnect "$NETWORK" "$CONTAINER_ID"
    ;;
  recover)
    docker restart "$CONTAINER_ID" >/dev/null 2>&1 || true
    docker unpause "$CONTAINER_ID" >/dev/null 2>&1 || true
    docker network connect "$NETWORK" "$CONTAINER_ID" >/dev/null 2>&1 || true
    ;;
  stress)
    docker exec -d "$CONTAINER_ID" python3 -c 'import math, time; end=time.time()+15
while time.time() < end:
    math.factorial(2000)
'
    ;;
  *)
    echo "Unknown mode: $MODE"
    exit 1
    ;;
esac

echo "Outage simulation complete."
