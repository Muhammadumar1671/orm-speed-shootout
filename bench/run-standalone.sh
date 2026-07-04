#!/usr/bin/env bash
# Benchmark each service STANDALONE: start it alone -> load test -> stop -> next.
# Each stack gets uncontended Postgres access and its own clean connection budget.
#
#   ./bench/run-standalone.sh                 # every service whose toolchain is installed
#   ./bench/run-standalone.sh node go         # only these
#
# Tunables (env): CONCURRENCY AGG_CONCURRENCY WARMUP_MS DURATION_MS ORDERS_MAX
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
[[ -f .env ]] && set -a && source .env && set +a

export DATABASE_URL="${DATABASE_URL:-postgresql://umar@localhost:5432/orm_bench}"
CORES="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

# bench params consumed by run.js
export CONCURRENCY="${CONCURRENCY:-50}"
export AGG_CONCURRENCY="${AGG_CONCURRENCY:-8}"
export WARMUP_MS="${WARMUP_MS:-3000}"
export DURATION_MS="${DURATION_MS:-8000}"
export ORDERS_MAX="${ORDERS_MAX:-2000000}"
export BENCH_OUT="$ROOT/bench/results.json"

DJANGO_PORT="${DJANGO_PORT:-8001}"; FASTAPI_PORT="${FASTAPI_PORT:-8002}"
NODE_PORT="${NODE_PORT:-8003}"; GO_PORT="${GO_PORT:-8004}"; RUBY_PORT="${RUBY_PORT:-8005}"
SPRING_PORT="${SPRING_PORT:-8006}"
SPRING_DATASOURCE_URL="${SPRING_DATASOURCE_URL:-jdbc:postgresql://localhost:5432/orm_bench}"
SPRING_DATASOURCE_USERNAME="${SPRING_DATASOURCE_USERNAME:-umar}"

mkdir -p bench/logs
rm -f "$BENCH_OUT"
echo "==> cores=$CORES  concurrency=$CONCURRENCY  agg=$AGG_CONCURRENCY  measure=${DURATION_MS}ms  orders_max=$ORDERS_MAX"

WHICH=("$@"); [[ ${#WHICH[@]} -eq 0 ]] && WHICH=(django fastapi node go ruby spring)

wait_health() { # port  — allow up to 90s (Go first-compile / Puma boot)
  for _ in $(seq 1 180); do curl -sf "http://127.0.0.1:$1/health" >/dev/null 2>&1 && return 0; sleep 0.5; done
  return 1
}

bench_one() { # key port  start_cmd...
  local key="$1" port="$2"; shift 2
  echo ""; echo "########## $key ##########"
  "$@" >"bench/logs/$key.log" 2>&1 &
  local pid=$!
  if ! wait_health "$port"; then
    echo "  !! $key failed to start — bench/logs/$key.log:"; tail -8 "bench/logs/$key.log"
    kill "$pid" 2>/dev/null; pkill -P "$pid" 2>/dev/null; return
  fi
  echo "  $key up (pid $pid) — benchmarking..."
  ONLY="$key" node bench/run.js
  kill "$pid" 2>/dev/null; pkill -P "$pid" 2>/dev/null
  for _ in $(seq 1 20); do curl -sf "http://127.0.0.1:$port/health" >/dev/null 2>&1 || break; sleep 0.5; done
  sleep 1  # let Postgres reap the closed connections
}

for key in "${WHICH[@]}"; do
  case "$key" in
    django)
      [[ -x services/django-app/.venv/bin/gunicorn ]] || { echo "skip django (no venv — see its README)"; continue; }
      bench_one django "$DJANGO_PORT" bash -c "cd services/django-app && source .venv/bin/activate && \
        POOL_SIZE=6 exec gunicorn wsgi:application --bind 127.0.0.1:$DJANGO_PORT --workers $CORES --log-level warning" ;;
    fastapi)
      [[ -x services/fastapi-app/.venv/bin/uvicorn ]] || { echo "skip fastapi (no venv — see its README)"; continue; }
      bench_one fastapi "$FASTAPI_PORT" bash -c "cd services/fastapi-app && source .venv/bin/activate && \
        POOL_SIZE=6 exec uvicorn main:app --port $FASTAPI_PORT --workers $CORES --no-access-log --log-level warning" ;;
    node)
      { [[ -d services/node-prisma/node_modules ]] && command -v node >/dev/null; } || { echo "skip node (npm install first)"; continue; }
      bench_one node "$NODE_PORT" bash -c "cd services/node-prisma && POOL_SIZE=50 NODE_PORT=$NODE_PORT exec node server.js" ;;
    go)
      command -v go >/dev/null || { echo "skip go (brew install go)"; continue; }
      bench_one go "$GO_PORT" bash -c "cd services/go-gorm && POOL_SIZE=50 GO_PORT=$GO_PORT exec go run ." ;;
    ruby)
      command -v bundle >/dev/null || { echo "skip ruby (need Ruby 3.x + bundle install — see its README)"; continue; }
      bench_one ruby "$RUBY_PORT" bash -c "cd services/ruby-ar && POOL_SIZE=5 RUBY_YJIT_ENABLE=1 \
        OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES \
        exec bundle exec puma -w $CORES -t 5:5 -p $RUBY_PORT config.ru" ;;
    spring)
      command -v java >/dev/null || { echo "skip spring (need JDK 17+)"; continue; }
      [[ -f services/spring-boot/target/orm-bench-spring.jar ]] || { echo "skip spring (run: cd services/spring-boot && mvn -q -DskipTests package)"; continue; }
      bench_one spring "$SPRING_PORT" bash -c "cd services/spring-boot && POOL_SIZE=50 SPRING_PORT=$SPRING_PORT \
        SPRING_DATASOURCE_URL='$SPRING_DATASOURCE_URL' SPRING_DATASOURCE_USERNAME='$SPRING_DATASOURCE_USERNAME' \
        exec java -jar target/orm-bench-spring.jar" ;;
    *) echo "unknown service: $key" ;;
  esac
done

echo ""; echo "=============================================="
node bench/run.js --summary
