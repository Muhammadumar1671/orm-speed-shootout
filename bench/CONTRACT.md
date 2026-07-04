# Endpoint Contract

Every service (Django, FastAPI, Node/Prisma, Go/GORM, Ruby/ActiveRecord) implements
these **four endpoints identically**. Same routes, same query semantics, same JSON
shape. This is what makes the comparison fair: the only thing that differs is the
stack + ORM sitting between Postgres and the HTTP response.

Each service listens on its own port (see root README).

---

## 1. `GET /health`
Liveness only — no DB access. Used to confirm the process is up before load testing.

```json
{ "status": "ok" }
```

---

## 2. `GET /orders/:id`  — point lookup + nested hydration
Fetch a single order by primary key, its owning user, and all its line items
(with product name). Exercises: PK lookup, 3-way join, nested-object serialization
+ ORM row→object hydration. **This is where ORM overhead shows most.**

`404` if the order id does not exist.

```json
{
  "id": 123,
  "status": "paid",
  "total_amount": "1234.56",
  "created_at": "2025-03-14T10:22:00Z",
  "user": {
    "id": 42,
    "email": "user42@example.com",
    "full_name": "User Number 42",
    "country": "US"
  },
  "items": [
    {
      "id": 9001,
      "product_id": 55,
      "product_name": "Product 55",
      "quantity": 3,
      "unit_price": "42.50"
    }
  ]
}
```

**SQL intent:**
```sql
SELECT ... FROM orders WHERE id = $1;                 -- + user via join/second query
SELECT oi.*, p.name FROM order_items oi
  JOIN products p ON p.id = oi.product_id
 WHERE oi.order_id = $1;
```

---

## 3. `GET /orders?status=<s>&limit=<n>&offset=<m>`  — filtered, paginated list
List orders filtered by `status`, newest first, with the owner's email and a
per-order line-item count. Exercises: indexed filter, ORDER BY, LIMIT/OFFSET
pagination, join + correlated aggregate.

- `status` optional (one of `pending|paid|shipped|delivered|cancelled`); omitted = all.
- `limit` default `50`, hard-capped at `200`.
- `offset` default `0`.

```json
{
  "limit": 50,
  "offset": 0,
  "count": 50,
  "orders": [
    {
      "id": 1999999,
      "status": "paid",
      "total_amount": "512.00",
      "created_at": "2025-06-30T12:00:00Z",
      "user_email": "user123@example.com",
      "item_count": 5
    }
  ]
}
```

**SQL intent:**
```sql
SELECT o.id, o.status, o.total_amount, o.created_at,
       u.email AS user_email,
       (SELECT count(*) FROM order_items oi WHERE oi.order_id = o.id) AS item_count
  FROM orders o
  JOIN users u ON u.id = o.user_id
 WHERE ($status IS NULL OR o.status = $status)
 ORDER BY o.created_at DESC
 LIMIT $limit OFFSET $offset;
```

---

## 4. `GET /stats/top-products?limit=<n>`  — heavy aggregation
Top products by revenue across the **entire** `order_items` table (10M+ rows).
Exercises: full-table aggregate scan, GROUP BY, ORDER BY, then a name lookup.
This endpoint is DB-bound — it tells you when the ORM stops mattering.

- `limit` default `10`, hard-capped at `100`.

```json
{
  "top_products": [
    {
      "product_id": 55,
      "product_name": "Product 55",
      "total_quantity": 15234,
      "total_revenue": "778123.50",
      "line_item_count": 4821
    }
  ]
}
```

**SQL intent — aggregate by `product_id` ONLY, then join names on the top N:**
```sql
-- step 1: aggregate (fast: 10k groups, parallel hash aggregate)
SELECT product_id,
       sum(quantity)                 AS total_quantity,
       sum(quantity * unit_price)    AS total_revenue,
       count(*)                      AS line_item_count
  FROM order_items
 GROUP BY product_id
 ORDER BY total_revenue DESC
 LIMIT $limit;
-- step 2: fetch product names for those <=N product_ids and merge.
```

> **Why not `GROUP BY product_id, p.name` with a join, and why not `count(DISTINCT order_id)`?**
> On 10M rows both are pathological on default Postgres: grouping by the joined text
> `name` makes the planner mis-estimate 10M groups and pick a disk-spilling sort
> (never finishes); `count(DISTINCT order_id)` must dedup ~1k ids across 10k groups
> (40s+). Aggregating by `product_id` with `count(*)` runs in ~1.7s via a parallel
> hash aggregate, then names are looked up on just the top N. All stacks do the same.

---

## Serialization rules (keep JSON identical across stacks)
- `NUMERIC` money fields (`total_amount`, `unit_price`, `total_revenue`) are emitted
  as **JSON strings** (e.g. `"1234.56"`) to avoid float rounding differences between
  stacks. `quantity`, counts, and ids are JSON numbers.
- Timestamps are ISO-8601 UTC strings.
- Field names and nesting exactly as shown above.
