from datetime import datetime

from fastapi import FastAPI

app = FastAPI()


@app.get('/')
def index():
    return {'message': 'DevOps Sandbox App', 'detail': 'Healthy environment container.'}


@app.get('/health')
def health():
    return {'status': 'ok', 'timestamp': datetime.utcnow().isoformat() + 'Z'}


@app.get('/info')
def info():
    return {'service': 'devops-sandbox-example-app', 'uptime': datetime.utcnow().isoformat() + 'Z'}


if __name__ == '__main__':
    import uvicorn

    uvicorn.run(app, host='0.0.0.0', port=5000)
