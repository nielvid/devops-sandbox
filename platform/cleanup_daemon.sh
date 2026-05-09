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
mkdir -p logs

while true; do
    now="$(date +%s)"
    for state_file in envs/*.json; do
        [ -f "$state_file" ] || continue
        should_expire="$(python3 - <<PY
import json, time
with open('$state_file') as fh:
    state = json.load(fh)
print(int(time.time()) > state.get('created_at', 0) + state.get('ttl', 0))
PY
)"
        if [ "$should_expire" = "True" ]; then
            env_id="$(basename "$state_file" .json)"
            printf '%s Expiring %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$env_id" >> logs/cleanup.log
            bash platform/destroy_env.sh "$env_id" >> logs/cleanup.log 2>&1 || printf '%s Failed to destroy %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$env_id" >> logs/cleanup.log
        fi
    done
    sleep 60
done
