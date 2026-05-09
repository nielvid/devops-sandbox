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

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 <env_id>"
  exit 1
fi

ENV_ID="$1"
STATE_FILE="envs/${ENV_ID}.json"
LOG_DIR="logs/${ENV_ID}"
ARCHIVE_DIR="logs/archived/${ENV_ID}"
CONF_FILE="nginx/conf.d/${ENV_ID}.conf"
NETWORK="${ENV_ID}_net"

if [ ! -f "$STATE_FILE" ]; then
  echo "State file not found for $ENV_ID"
  exit 1
fi

containers="$(docker ps -aq --filter "label=sandbox.env=$ENV_ID" || true)"
if [ -n "$containers" ]; then
  docker rm -f $containers >/dev/null 2>&1 || true
fi

if [ -f "$LOG_DIR/logship.pid" ]; then
  pid="$(cat "$LOG_DIR/logship.pid")"
  kill "$pid" >/dev/null 2>&1 || true
  rm -f "$LOG_DIR/logship.pid"
fi

if [ -f "$CONF_FILE" ]; then
  rm -f "$CONF_FILE"
  docker exec devops-sandbox-nginx nginx -s reload >/dev/null 2>&1 || true
fi

mkdir -p "$ARCHIVE_DIR"
if [ -d "$LOG_DIR" ]; then
  mv "$LOG_DIR" "$ARCHIVE_DIR/" >/dev/null 2>&1 || true
fi

docker network disconnect "$NETWORK" devops-sandbox-nginx >/dev/null 2>&1 || true
docker network rm "$NETWORK" >/dev/null 2>&1 || true
rm -f "$STATE_FILE"
echo "Environment $ENV_ID destroyed and logs archived to $ARCHIVE_DIR"
