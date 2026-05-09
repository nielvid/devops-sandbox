SHELL := /bin/bash
ROOT := $(shell pwd)
ifneq (,$(wildcard .env))
  include .env
endif
APP_IMAGE := devops-sandbox-app
NGINX_CONTAINER := devops-sandbox-nginx
NGINX_IMAGE := nginx:stable
NGINX_PORT ?= 8080
API_PORT ?= 5001
PYTHON ?= python3
VENV_DIR := .venv
VENV_PY := $(VENV_DIR)/bin/python

.PHONY: up down build create destroy logs health simulate clean deps

up: deps build
	mkdir -p envs logs logs/archived nginx/conf.d
	@if ! docker container inspect $(NGINX_CONTAINER) >/dev/null 2>&1; then \
	  docker run -d --name $(NGINX_CONTAINER) -p $(NGINX_PORT):80 \
	    -v "$(ROOT)/nginx/nginx.conf:/etc/nginx/nginx.conf:ro" \
	    -v "$(ROOT)/nginx/conf.d:/etc/nginx/conf.d:ro" \
	    $(NGINX_IMAGE); \
	else \
	  docker start $(NGINX_CONTAINER) >/dev/null 2>&1; \
	fi
	@if [ -f logs/api.pid ] && kill -0 $$(cat logs/api.pid) >/dev/null 2>&1; then \
	  echo "API already running"; \
	else \
	  nohup $(VENV_PY) platform/api.py >> logs/api.log 2>&1 & echo $$! > logs/api.pid; \
	fi
	@if [ -f logs/cleanup.pid ] && kill -0 $$(cat logs/cleanup.pid) >/dev/null 2>&1; then \
	  echo "Cleanup daemon already running"; \
	else \
	  nohup bash platform/cleanup_daemon.sh >> logs/cleanup.log 2>&1 & echo $$! > logs/cleanup.pid; \
	fi
	@if [ -f logs/monitor.pid ] && kill -0 $$(cat logs/monitor.pid) >/dev/null 2>&1; then \
	  echo "Health poller already running"; \
	else \
	  nohup python3 monitor/health_poller.py >> logs/monitor.log 2>&1 & echo $$! > logs/monitor.pid; \
	fi
	@echo "Platform up. Nginx listening on http://localhost:$(NGINX_PORT)/"

build:
	@if docker image inspect $(APP_IMAGE) >/dev/null 2>&1; then \
	  echo "Using existing image $(APP_IMAGE)"; \
	else \
	  docker build -t $(APP_IMAGE) platform || { \
	    echo "\nERROR: Docker build failed. Ensure Docker can reach docker.io or configure an HTTPS proxy for Docker Desktop."; \
	    echo "If you are behind a proxy, configure it in Docker Desktop settings or use a network with internet access."; \
	    exit 1; \
	  }; \
	fi

deps:
	@if [ ! -d "$(VENV_DIR)" ]; then \
	  $(PYTHON) -m venv $(VENV_DIR); \
	fi
	$(VENV_PY) -m pip install --upgrade pip >/dev/null 2>&1
	$(VENV_PY) -m pip install fastapi uvicorn >/dev/null 2>&1

create:
	@read -p "Environment name: " name; \
	read -p "TTL minutes [30]: " ttl; \
	ttl=$${ttl:-30}; \
	bash platform/create_env.sh "$$name" "$$ttl"

down:
	@if [ -f logs/api.pid ]; then kill "$$(cat logs/api.pid)" >/dev/null 2>&1 || true; rm -f logs/api.pid; fi
	@if [ -f logs/cleanup.pid ]; then kill "$$(cat logs/cleanup.pid)" >/dev/null 2>&1 || true; rm -f logs/cleanup.pid; fi
	@if [ -f logs/monitor.pid ]; then kill "$$(cat logs/monitor.pid)" >/dev/null 2>&1 || true; rm -f logs/monitor.pid; fi
	@for state in envs/*.json; do \
	  [ -f "$$state" ] || continue; \
	  bash platform/destroy_env.sh "$$(basename "$$state" .json)"; \
	done
	@docker rm -f $(NGINX_CONTAINER) >/dev/null 2>&1 || true

destroy:
	@if [ -z "$(ENV)" ]; then echo "ENV is undefined. Use make destroy ENV=env-xxxx"; exit 1; fi
	bash platform/destroy_env.sh $(ENV)

logs:
	@if [ -z "$(ENV)" ]; then echo "ENV is undefined. Use make logs ENV=env-xxxx"; exit 1; fi
	LOGFILE="logs/$(ENV)/app.log"; \
	if [ ! -f "$$LOGFILE" ]; then echo "Log file not found: $$LOGFILE"; exit 1; fi; \
	tail -n 100 -f "$$LOGFILE"

health:
	python3 - <<'PY'
	import json
	from pathlib import Path
	from time import time
	root = Path('.')
	env_dir = root / 'envs'
	for path in sorted(env_dir.glob('*.json')):
	    with path.open() as fh:
	        state = json.load(fh)
	    remaining = max(0, state.get('created_at', 0) + state.get('ttl', 0) - int(time()))
	    print(f"{state['id']}\t{state.get('name','unknown')}\t{state.get('status','unknown')}\t{remaining}s remaining\t{state.get('route')}")
	PY

simulate:
	@if [ -z "$(ENV)" ] || [ -z "$(MODE)" ]; then echo "ENV and MODE are required. Use make simulate ENV=env-xxxx MODE=crash"; exit 1; fi
	bash platform/simulate_outage.sh --env $(ENV) --mode $(MODE)

clean: down
	rm -rf envs/* logs/* nginx/conf.d/*.conf
	mkdir -p envs logs nginx/conf.d
