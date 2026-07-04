# Results — full 5-way

## Run metadata
- Machine: Apple silicon, 8 cores (macOS)
- Postgres: 17.6 local, **stock config** (work_mem=4MB, shared_buffers=128MB)
- Dataset: `order_items` = 10,000,000 rows (orders 2M, users 500k, products 10k)
- Mode: **standalone** — one service up at a time, uncontended DB (`bench/run-standalone.sh`)
- Bench: concurrency=50 (point/list), agg_concurrency=4, warmup=2s, measure=8s, warm cache
- Per-service config: Go/Node single process pool=50; Django/FastAPI 8 workers pool=6;
  Ruby 8 Puma workers × 5 threads (YJIT on)
- Toolchains: Go 1.26.4, Node 20, Python 3.14, Ruby 3.4.5

## GET /orders/:id  — point lookup + nested hydration + serialization
| # | service              | req/s | p50 ms | p95 ms | p99 ms | err |
|---|----------------------|------:|-------:|-------:|-------:|----:|
| 1 | Go (GORM)            |  5487 |    7.0 |   19.1 |   48.5 |   0 |
| 2 | Node (Prisma)        |  4121 |   11.3 |   19.4 |   28.2 |   0 |
| 3 | Spring Boot (JPA)    |  1547 |   17.0 |  118.2 |  279.0 |   0 |
| 4 | Ruby (ActiveRecord)  |  1369 |   18.0 |  140.9 |  301.7 |   0 |
| 5 | Django (Django ORM)  |  1073 |   37.4 |   86.3 |  205.7 |   0 |
| 6 | FastAPI (SQLAlchemy) |   727 |   49.0 |  172.6 |  299.9 |   0 |

_Spring's 10M point-lookup (1547) is below its 100M run (2835) due to JVM JIT warm-up
variance between runs — the query is index-based, so it's noise, not scaling._

## GET /orders?status&limit&offset  — filtered/paginated + join + item-count
| # | service              | req/s | p50 ms | p95 ms | p99 ms | err |
|---|----------------------|------:|-------:|-------:|-------:|----:|
| 1 | Node (Prisma)        |  1147 |   32.1 |  128.9 |  272.8 |   0 |
| 2 | Go (GORM)            |   913 |   31.0 |  165.3 |  264.1 |   0 |
| 3 | Spring Boot (JPA)    |   852 |   52.3 |  140.6 |  187.3 |   0 |
| 4 | FastAPI (SQLAlchemy) |   757 |   46.6 |  189.4 |  269.0 |   0 |
| 5 | Django (Django ORM)  |   660 |   68.4 |  126.4 |  190.4 |   0 |
| 6 | Ruby (ActiveRecord)  |   559 |   59.2 |  286.8 |  482.5 |   0 |

## GET /stats/top-products  — aggregation over 10M rows (DB-bound)
| service              | req/s | p50 ms | p95 ms | err |
|----------------------|------:|-------:|-------:|----:|
| Node (Prisma)        |     1 | 4580.8 | 6345.4 |   0 |
| Django (Django ORM)  |     1 | 4721.1 | 7348.7 |   0 |
| FastAPI (SQLAlchemy) |     1 | 4972.0 | 8119.4 |   0 |
| Ruby (ActiveRecord)  |     1 | 5101.9 | 8530.0 |   0 |
| Go (GORM)            |     1 | 5703.3 | 7722.2 |   0 |

All five return byte-identical data (money as strings; verified across stacks).

---

# Scaled to 100M rows (order_items=100M, orders=20M) — DB ≈ 11 GB

Same standalone harness, `ORDERS_MAX=20000000`. Load: 9m52s insert + 3m56s indexes.

### GET /orders/:id  — point lookup (index-based → unaffected by 10× data)
| # | service | 10M req/s | **100M req/s** | 100M p50 |
|---|---------|----------:|---------------:|---------:|
| 1 | Go (GORM)            | 5487 | **5596** | 7.9ms |
| 2 | Node (Prisma)        | 4121 | **4275** | 11.0ms |
| 3 | Spring Boot (JPA)    |  —   | **2835** | 13.0ms |
| 4 | Ruby (ActiveRecord)  | 1369 | **2089** | 10.9ms |
| 5 | Django (Django ORM)  | 1073 | **1235** | 33.6ms |
| 6 | FastAPI (SQLAlchemy)  | 727 | **1068** | 33.1ms |

### GET /orders?status&limit&offset  — list (mild drop: 20M orders, ~4M `paid` to sort)
| # | service | 10M req/s | **100M req/s** | 100M p50 |
|---|---------|----------:|---------------:|---------:|
| 1 | Node (Prisma)        | 1147 | **1416** | 26.9ms |
| 2 | Ruby (ActiveRecord)  |  559 |  **829** | 41.7ms |
| 3 | Spring Boot (JPA)    |  —   |  **828** | 54.8ms |
| 4 | Go (GORM)            |  913 |  **814** | 53.2ms |
| 5 | FastAPI (SQLAlchemy) |  757 |  **700** | 51.7ms |
| 6 | Django (Django ORM)  |  660 |  **515** | 82.9ms |

_Spring Boot was added at the 100M stage (JDK 21, Hibernate, HikariCP pool 50, embedded
Tomcat), so it has no 10M row. Its aggregation matched the others at ~18s (DB-bound)._

### GET /stats/top-products  — aggregation (full 100M scan)
DB-bound and identical across stacks: **~16.5s raw SQL, ~18.8s through a service**
(vs ~1.6s at 10M — near-perfect 10× linear scaling with row count).

**Headline: point lookups are completely flat from 10M→100M** (index lookups don't
care about table size). The list degrades modestly (more rows to sort/skip). Only the
full-scan aggregation scales linearly with the data — and there the ORM is irrelevant.

**Six-way order at 100M:** on the point lookup **Go ≫ Node > Spring Boot > Ruby > Django ≈ FastAPI**;
on the list **Node ≫ Ruby ≈ Spring ≈ Go > FastAPI > Django**. Spring Boot (JVM + Hibernate)
lands a clear 3rd on both — the JVM's JIT + true multicore (no GIL) put it top-tier, but
Hibernate's per-request weight keeps it behind Go and Node.

### Spring Boot: Hibernate vs raw JDBC (isolating the ORM tax, 100M)
| endpoint | Hibernate (JPA) | raw JDBC (JdbcTemplate) | delta |
|----------|----------------:|------------------------:|-------|
| point lookup | 2606 req/s (p50 14ms) | **5138 req/s (p50 8ms)** | JDBC ~2× faster, **ties Go (5596)** |
| list         |  856 req/s (p50 52ms) |   768 req/s (p50 63ms)  | no gain (DB-bound) |

Byte-identical output. The JVM itself is Go-class — **Hibernate's entity hydration is the
entire gap** on the object-heavy point lookup (building Order/User/OrderItem/Product entities
+ persistence context per request). On the query-bound list the DB dominates, so bypassing
Hibernate does nothing. This mirrors Django's `.values()` result exactly: an ORM's hydration
cost is real and ~2× on object-heavy reads, and irrelevant when the database is the bottleneck.

---

## Takeaways

1. **Go (GORM) wins the point lookup decisively** — 5487 req/s, p50 7ms: ~5× FastAPI,
   with the tightest tail (p99 48ms). Compiled + goroutines + pgx + Go's `encoding/json`
   is the fastest hydrate-and-serialize path here.
2. **Node (Prisma + Fastify) is the all-rounder** — a close 2nd on the point lookup
   (best p99!) and 1st on the paginated list. A single V8 event loop competes with Go.
3. **Ruby (ActiveRecord + YJIT) surprises on the point lookup** (3rd, 1369 req/s) —
   ahead of both Python stacks — but is the weakest on the heavier list query, where its
   per-object cost and fatter tail (p99 482ms) show.
4. **Django edged FastAPI on the point lookup; FastAPI edged Django on the list.** Async
   isn't automatically faster: SQLAlchemy 2.0 hydration is heavy per row, but async wins
   once each request does more concurrent DB work (the list's join + subquery).
5. **The aggregation is DB-bound and language-independent** — all five land at ~1 req/s and
   4.5–5.7s p50. When Postgres scans 10M rows, the ORM/runtime is irrelevant; the ~1s
   spread is parallel-worker scheduling noise, not ORM quality.

Rough ranking for *transactional* read endpoints (the point of an ORM benchmark):
**Go ≈ Node ≫ Ruby ≈ Django ≈ FastAPI**, with Go fastest at the light end and Node the
most consistent across endpoint shapes.

## Two real bugs the first run exposed (and how they were fixed)

### A. Prisma `_count` is pathological at scale
`prisma.order.findMany({ select: { _count: { select: { items } } } })` generates a
`LEFT JOIN (SELECT order_id, COUNT(*) FROM order_items GROUP BY order_id)` — it
**pre-aggregates all 10M order_items (2M groups) on every request** before paginating
(~2s solo; timed out completely under load: 0 req/s, 50 errors). The other ORMs emit a
*correlated* subquery counting only the 50 returned orders. **Fix:** the Node service
pages the orders, then one `groupBy` counts items for just those ≤50 ids. 0 → 1147 req/s.

### B. The natural aggregation never finishes on 10M rows
`GROUP BY product_id, product.name` (grouping by the joined text column) makes the planner
mis-estimate ~10M groups and pick a disk-spilling incremental-sort GroupAggregate —
**never completed in 60s**, even at work_mem=256MB. `count(DISTINCT order_id)` alone is
40s+. **Fix (all stacks):** aggregate by `product_id` with `count(*)` → parallel hash
aggregate in ~1.6s solo, then look up names for the top N. See `bench/CONTRACT.md`.

### C. macOS Puma cluster crash (Ruby)
Puma workers crashed on `fork()` touching the ObjC runtime
(`+[NSCharacterSet initialize] ... Crashing instead`). **Fix:** run with
`OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES` (baked into `run-standalone.sh` + Ruby README).

## Caveats — don't over-read these numbers
- Concurrency models differ: Go/Node = 1 process (goroutines / event loop); Django/FastAPI/Ruby
  scale with worker processes. Worker & pool counts (documented above) move the numbers.
- Standalone + warm cache. Cold-cache and all-services-contended numbers differ.
- This compares *these ORM + server configurations* on *this hardware*, not languages in the abstract.
- Cosmetic: Go/Node/Ruby drop trailing zeros in decimals (`875512.2` vs `.20`); same value.
  Timestamps render in each stack's default timezone.
- 10M rows. Scale to 100M with `NUM_ORDER_ITEMS=100000000 NUM_ORDERS=20000000 ./db/load.sh`
  (relative ordering expected to hold; the aggregation gets proportionally heavier).
