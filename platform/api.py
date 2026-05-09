import json
import os
import subprocess
from collections import deque
from pathlib import Path

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse
import uvicorn

ROOT = Path(__file__).resolve().parent.parent
ENV_FILE = ROOT / '.env'
if ENV_FILE.exists():
    for line in ENV_FILE.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        if '=' not in line:
            continue
        key, value = line.split('=', 1)
        os.environ.setdefault(key.strip(), value.strip())

ENV_DIR = ROOT / 'envs'
LOG_DIR = ROOT / 'logs'

app = FastAPI()


def load_state(env_id):
    path = ENV_DIR / f'{env_id}.json'
    if not path.exists():
        return None
    with path.open() as fh:
        return json.load(fh)


def list_envs():
    envs = []
    for path in sorted(ENV_DIR.glob('*.json')):
        with path.open() as fh:
            state = json.load(fh)
        now = int(__import__('time').time())
        remaining = max(0, state.get('created_at', 0) +
                        state.get('ttl', 0) - now)
        state['ttl_remaining'] = remaining
        envs.append(state)
    return envs


def run_script(args):
    proc = subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


@app.post('/envs')
async def create_env(request: Request):
    payload = {}
    try:
        payload = await request.json()
    except Exception:
        pass

    name = payload.get('name') or request.query_params.get('name')
    ttl = payload.get('ttl') or request.query_params.get('ttl') or '30'
    if not name:
        raise HTTPException(status_code=400, detail='name is required')

    code, out, err = run_script(
        ['bash', 'platform/create_env.sh', name, str(ttl)])
    if code != 0:
        raise HTTPException(status_code=500, detail=err or out)
    return JSONResponse(content={'message': out}, status_code=201)


@app.get('/envs')
def get_envs():
    return list_envs()


@app.delete('/envs/{env_id}')
def delete_env(env_id: str):
    code, out, err = run_script(['bash', 'platform/destroy_env.sh', env_id])
    if code != 0:
        raise HTTPException(status_code=500, detail=err or out)
    return {'message': out}


@app.get('/envs/{env_id}/logs')
def get_logs(env_id: str):
    log_file = LOG_DIR / env_id / 'app.log'
    if not log_file.exists():
        raise HTTPException(status_code=404, detail='app log not found')
    lines = deque(maxlen=100)
    with log_file.open(errors='ignore') as fh:
        for line in fh:
            lines.append(line.rstrip('\n'))
    return {'lines': list(lines)}


@app.get('/envs/{env_id}/health')
def get_health(env_id: str):
    health_file = LOG_DIR / env_id / 'health.log'
    if not health_file.exists():
        raise HTTPException(status_code=404, detail='health log not found')
    lines = deque(maxlen=10)
    with health_file.open(errors='ignore') as fh:
        for line in fh:
            lines.append(line.rstrip('\n'))
    result = []
    for line in lines:
        parts = line.split(' | ')
        if len(parts) == 3:
            result.append(
                {'timestamp': parts[0], 'status': parts[1], 'latency_ms': parts[2]})
        else:
            result.append({'message': line})
    return {'results': result}


@app.post('/envs/{env_id}/outage')
async def outage(env_id: str, request: Request):
    payload = {}
    try:
        payload = await request.json()
    except Exception:
        pass
    mode = payload.get('mode')
    if not mode:
        raise HTTPException(status_code=400, detail='mode is required')
    code, out, err = run_script(
        ['bash', 'platform/simulate_outage.sh', '--env', env_id, '--mode', mode])
    if code != 0:
        raise HTTPException(status_code=500, detail=err or out)
    return {'message': out}


@app.get('/')
def index():
    return {'service': 'devops-sandbox-control-api', 'version': '1.0'}


if __name__ == '__main__':
    host = os.getenv('API_HOST', '0.0.0.0')
    port = int(os.getenv('API_PORT', '5001'))
    uvicorn.run(app, host=host, port=port)
