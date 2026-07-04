# ORM Speed Shootout — Django · FastAPI · Node · Go · Ruby

Benchmark how fast five backend stacks retrieve data from Postgres and serialize it
to a frontend over an HTTP GET, using each stack's popular ORM against an **identical**
schema and dataset (10M+ rows in `order_items`).

| Stack    | Language | ORM / data layer      | Web server            | Port |
|----------|----------|-----------------------|-----------------------|------|
| Django   | Python   | Django ORM            | Gunicorn (sync)       | 8001 |
| FastAPI  | Python   | SQLAlchemy 2 (async)  | Uvicorn               | 8002 |
| Node     | JS       | Prisma                | Fastify               | 8003 |
| Go       | Go       | GORM                  | net/http + chi        | 8004 |
| Ruby     | Ruby     | ActiveRecord          | Puma + Sinatra        | 8005 |

All five expose the **same four endpoints** — see [bench/CONTRACT.md](bench/CONTRACT.md).

## What is actually being measured

An end-to-end GET latency bundles four costs. Keep them in mind when reading results:

1. **DB driver** — libpq / asyncpg / node-postgres / pgx / ruby-pg
2. **ORM overhead** — query building + row→object hydration
3. **JSON serialization** — often the biggest differentiator at scale
4. **Runtime concurrency** — event loop (Node) vs goroutines (Go) vs threads/workers (Ruby/Python)

The three DB endpoints are chosen to spread these out:
- `/orders/:id` — light query, heavy **ORM hydration + nested serialization**
- `/orders?...` — medium filtered/paginated query with a join + aggregate
- `/stats/top-products` — **DB-bound** full scan of 10M rows (shows when the ORM stops mattering)

> ⚠️ This is not a claim that "language X is faster than Y." It compares *these specific
> ORM + server configurations*. Concurrency models differ; each service is run in a
> reasonable production-style config, documented in its own README.

## Prerequisites

- **Postgres** running locally (you have 17.6 ✓). 10M rows ≈ a few GB of disk.
- **Python 3.11+** (you have 3.14 ✓) — Django & FastAPI services
- **Node 18+** (you have 20 ✓) — Prisma service
- **Go 1.21+** — GORM service — ⚠️ *not installed*: `brew install go`
- **Ruby 3.1+** — ActiveRecord service — ⚠️ *system Ruby is 2.6*; for a fair result
  (Ruby 3.3 has YJIT and is much faster): `brew install ruby` then restart your shell.

## Quick start

```bash
cp .env.example .env          # edit DATABASE_URL if needed
createdb orm_bench            # create the database

# Load data (10M order_items — the working size). Scale later with env vars.
./db/load.sh
# 100M version:  NUM_ORDER_ITEMS=100000000 NUM_ORDERS=20000000 ./db/load.sh

# Start each service (separate terminals) — see each services/*/README.md
# Then run the benchmark against all of them:
node bench/run.js
```

## Layout

```
db/           schema.sql, seed.sql, indexes.sql, load.sh   (shared Postgres setup)
bench/        CONTRACT.md (endpoint spec), run.js (load runner), k6.js (optional)
services/
  django-app/     Django ORM + Gunicorn
  fastapi-app/    SQLAlchemy async + Uvicorn
  node-prisma/    Prisma + Fastify
  go-gorm/        GORM + chi
  ruby-ar/        ActiveRecord + Sinatra + Puma
```

Each service directory has its own README with exact install + run commands.
