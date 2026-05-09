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

if ! command -v docker >/dev/null 2>&1; then
  echo "Docker is required to create an environment."
  exit 1
fi

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <name> [ttl_minutes]"
  exit 1
fi

NAME="$1"
TTL_MINUTES="${2:-30}"
if ! [[ "$TTL_MINUTES" =~ ^[0-9]+$ ]]; then
  echo "TTL must be an integer number of minutes."
  exit 1
fi

TTL_SECONDS=$((TTL_MINUTES * 60))
ENV_ID="env-$(python3 - <<'PY'
import uuid
print(uuid.uuid4().hex[:8])
PY
)"
NETWORK="${ENV_ID}_net"
APP_CONTAINER="app_${ENV_ID}"
CONF_FILE="nginx/conf.d/${ENV_ID}.conf"
STATE_FILE="envs/${ENV_ID}.json"
LOG_DIR="logs/${ENV_ID}"
NGINX_PORT="${NGINX_HTTP_PORT:-${NGINX_PORT:-8080}}"
ROUTE="http://localhost:${NGINX_PORT}/env/${ENV_ID}/"

mkdir -p envs logs logs/archived "$LOG_DIR"

if [ -z "$(docker ps -q -f name=devops-sandbox-nginx)" ]; then
  echo "Nginx platform container is not running. Run 'make up' first."
  exit 1
fi

if ! docker image inspect devops-sandbox-app >/dev/null 2>&1; then
  echo "App container image 'devops-sandbox-app' not found. Run 'make build' or 'make up' first."
  exit 1
fi

if docker network inspect "$NETWORK" >/dev/null 2>&1; then
  echo "Network $NETWORK already exists."
  exit 1
fi

docker network create "$NETWORK" >/dev/null

echo "Starting app container $APP_CONTAINER on network $NETWORK..."
docker run -d \
  --name "$APP_CONTAINER" \
  --network "$NETWORK" \
  --label "sandbox.env=$ENV_ID" \
  devops-sandbox-app >/dev/null

docker network connect "$NETWORK" devops-sandbox-nginx >/dev/null 2>&1 || true

cat > "$CONF_FILE" <<EOF
server {
    listen 80;
    server_name _;

    location /env/${ENV_ID} {
        return 301 /env/${ENV_ID}/;
    }

    location /env/${ENV_ID}/ {
        proxy_pass http://$APP_CONTAINER:5000/;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_http_version 1.1;
        proxy_set_header Connection "";
    }
}
EOF

if ! docker exec devops-sandbox-nginx nginx -s reload >/dev/null 2>&1; then
  echo "Failed to reload Nginx."
  exit 1
fi

cat > "${STATE_FILE}.tmp" <<EOF
{
  "id": "${ENV_ID}",
  "name": "${NAME}",
  "created_at": $(date +%s),
  "ttl": ${TTL_SECONDS},
  "status": "active",
  "failure_count": 0,
  "app_container": "${APP_CONTAINER}",
  "network": "${NETWORK}",
  "route": "${ROUTE}"
}
EOF
mv "${STATE_FILE}.tmp" "$STATE_FILE"

nohup docker logs -f "$APP_CONTAINER" >> "$LOG_DIR/app.log" 2>&1 &
echo "$!" > "$LOG_DIR/logship.pid"

echo "Environment created: $ENV_ID"
echo "URL: $ROUTE"
echo "TTL: ${TTL_MINUTES} minutes"
