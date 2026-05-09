#!/usr/bin/env python3
import json
import os
import time
import urllib.error
import urllib.request
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENV_DIR = ROOT / 'envs'
LOG_DIR = ROOT / 'logs'
SLEEP_SECONDS = 30


def load_state(path):
    with path.open() as fh:
        return json.load(fh)


def save_state(state, path):
    tmp = path.with_suffix('.json.tmp')
    with tmp.open('w') as fh:
        json.dump(state, fh, indent=2)
    tmp.replace(path)


def health_url(state):
    route = state.get('route', f'http://localhost:8080/env/{state["id"]}/')
    route = route.rstrip('/') + '/health'
    return route


def append_health_log(env_id, timestamp, status, latency):
    env_log = LOG_DIR / env_id / 'health.log'
    env_log.parent.mkdir(parents=True, exist_ok=True)
    with env_log.open('a') as fh:
        fh.write(f'{timestamp} | {status} | {latency}\n')


def check_env(path):
    state = load_state(path)
    env_id = state['id']
    url = health_url(state)
    timestamp = datetime.utcnow().isoformat() + 'Z'
    latency_ms = 0
    status = 'unknown'
    ok = False
    try:
        start = time.time()
        req = urllib.request.Request(
            url, headers={'User-Agent': 'devops-sandbox-monitor'})
        with urllib.request.urlopen(req, timeout=10) as resp:
            latency_ms = int((time.time() - start) * 1000)
            status = resp.getcode()
            ok = status == 200
    except urllib.error.HTTPError as exc:
        latency_ms = int((time.time() - start) * 1000)
        status = exc.code
    except Exception as exc:
        status = type(exc).__name__

    if ok:
        state['failure_count'] = 0
        state['status'] = 'active'
    else:
        state['failure_count'] = state.get('failure_count', 0) + 1
        if state['failure_count'] >= 3:
            if state.get('status') != 'degraded':
                print(
                    f'WARNING: {env_id} degraded after 3 failed health checks')
            state['status'] = 'degraded'

    save_state(state, path)
    append_health_log(env_id, timestamp, status, latency_ms)


def main():
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    while True:
        for state_file in sorted(ENV_DIR.glob('*.json')):
            if not state_file.exists():
                continue
            try:
                check_env(state_file)
            except Exception as exc:
                print(f'Health poller error for {state_file.name}: {exc}')
        time.sleep(SLEEP_SECONDS)


if __name__ == '__main__':
    main()
