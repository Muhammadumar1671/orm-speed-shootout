#!/usr/bin/env bash
# Start every service whose toolchain is installed, in benchmark config, in the
# background. Logs -> bench/logs/<svc>.log, PIDs -> bench/.pids. Stop with stop-all.sh.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
[[ -f .env ]] && set -a && source .env && set +a

export DATABASE_URL="${DATABASE_URL:-postgresql://umar@localhost:5432/orm_bench}"
export POOL_SIZE="${POOL_SIZE:-20}"
WORKERS="${WORKERS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}"

DJANGO_PORT="${DJANGO_PORT:-8001}"
FASTAPI_PORT="${FASTAPI_PORT:-8002}"
NODE_PORT="${NODE_PORT:-8003}"
GO_PORT="${GO_PORT:-8004}"
RUBY_PORT="${RUBY_PORT:-8005}"

mkdir -p bench/logs
: > bench/.pids

start() { # name  logfile  command...
  local name="$1" log="$2"; shift 2
  echo "  starting $name ..."
  ( "$@" ) >"$log" 2>&1 &
  echo "$name $!" >> bench/.pids
}

echo "==> workers=$WORKERS pool=$POOL_SIZE db=$DATABASE_URL"

# --- Django (Gunicorn, sync) ------------------------------------------------
if [[ -x services/django-app/.venv/bin/gunicorn ]]; then
  start django bench/logs/django.log bash -c "cd services/django-app && source .venv/bin/activate && \
    exec gunicorn wsgi:application --bind 127.0.0.1:$DJANGO_PORT --workers $WORKERS --log-level warning"
else
  echo "  · skip django — run: cd services/django-app && python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt"
fi

# --- FastAPI (Uvicorn, async) ----------------------------------------------
if [[ -x services/fastapi-app/.venv/bin/uvicorn ]]; then
  start fastapi bench/logs/fastapi.log bash -c "cd services/fastapi-app && source .venv/bin/activate && \
    exec uvicorn main:app --port $FASTAPI_PORT --workers $WORKERS --no-access-log --log-level warning"
else
  echo "  · skip fastapi — run its README install steps first"
fi

# --- Node (Prisma + Fastify, single event loop) ----------------------------
if [[ -d services/node-prisma/node_modules ]] && command -v node >/dev/null; then
  start node bench/logs/node.log bash -c "cd services/node-prisma && NODE_PORT=$NODE_PORT exec node server.js"
else
  echo "  · skip node — run: cd services/node-prisma && npm install && npx prisma generate"
fi

# --- Go (GORM + chi) --------------------------------------------------------
if command -v go >/dev/null; then
  start go bench/logs/go.log bash -c "cd services/go-gorm && GO_PORT=$GO_PORT exec go run ."
else
  echo "  · skip go — install: brew install go"
fi

# --- Ruby (ActiveRecord + Sinatra + Puma) ----------------------------------
if command -v bundle >/dev/null && [[ -d services/ruby-ar/vendor/bundle || -f services/ruby-ar/Gemfile.lock ]]; then
  start ruby bench/logs/ruby.log bash -c "cd services/ruby-ar && RUBY_YJIT_ENABLE=1 \
    exec bundle exec puma -w $WORKERS -t 5:5 -p $RUBY_PORT config.ru"
else
  echo "  · skip ruby — needs Ruby 3.x + bundle install (see services/ruby-ar/README.md)"
fi

echo "==> waiting for health checks..."
sleep 3
for p in $DJANGO_PORT $FASTAPI_PORT $NODE_PORT $GO_PORT $RUBY_PORT; do
  if curl -sf "http://127.0.0.1:$p/health" >/dev/null 2>&1; then
    echo "  ✓ :$p up"
  fi
done
echo "==> PIDs in bench/.pids. Run 'node bench/run.js' then './bench/stop-all.sh'."
