#!/usr/bin/env bash
# ============================================================================
# load.sh — create schema, seed data, build indexes. Idempotent (drops first).
#
# Scale via env vars. Defaults = the 10M working size. To go to 100M:
#     NUM_ORDER_ITEMS=100000000 NUM_ORDERS=20000000 ./db/load.sh
#
# Requires: psql on PATH and a reachable Postgres. Configure with DATABASE_URL
# or the standard PG* env vars (PGHOST, PGPORT, PGUSER, PGDATABASE, PGPASSWORD).
# ============================================================================
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- row-count knobs (10M working size) ------------------------------------
NUM_CATEGORIES="${NUM_CATEGORIES:-50}"
NUM_PRODUCTS="${NUM_PRODUCTS:-10000}"
NUM_USERS="${NUM_USERS:-500000}"
NUM_ORDERS="${NUM_ORDERS:-2000000}"
NUM_ORDER_ITEMS="${NUM_ORDER_ITEMS:-10000000}"

# psql connects via DATABASE_URL if set, otherwise via PG* env vars.
PSQL=(psql -v ON_ERROR_STOP=1 --quiet)
if [[ -n "${DATABASE_URL:-}" ]]; then
    PSQL+=("${DATABASE_URL}")
fi

echo "==> Target rows: categories=$NUM_CATEGORIES products=$NUM_PRODUCTS users=$NUM_USERS orders=$NUM_ORDERS order_items=$NUM_ORDER_ITEMS"

echo "==> [1/3] Creating schema..."
"${PSQL[@]}" -f "$DIR/schema.sql"

echo "==> [2/3] Seeding data (order_items may take a while)..."
time "${PSQL[@]}" \
    -v num_categories="$NUM_CATEGORIES" \
    -v num_products="$NUM_PRODUCTS" \
    -v num_users="$NUM_USERS" \
    -v num_orders="$NUM_ORDERS" \
    -v num_order_items="$NUM_ORDER_ITEMS" \
    -f "$DIR/seed.sql"

echo "==> [3/3] Building indexes + constraints..."
time "${PSQL[@]}" -f "$DIR/indexes.sql"

echo "==> Done. Row counts:"
"${PSQL[@]}" -c "SELECT 'order_items' AS t, count(*) FROM order_items
                 UNION ALL SELECT 'orders', count(*) FROM orders
                 UNION ALL SELECT 'users',  count(*) FROM users
                 UNION ALL SELECT 'products', count(*) FROM products;"
