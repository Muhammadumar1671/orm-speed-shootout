# Node service — Prisma + Fastify

```bash
cd services/node-prisma
npm install

export DATABASE_URL="postgresql://umar@localhost:5432/orm_bench"
export POOL_SIZE=20
export NODE_PORT=8003

npx prisma generate     # generate the client from prisma/schema.prisma
npm start
```

- ORM: Prisma. `include` for nested `/orders/:id`, `_count` for `item_count`.
- The `/stats/top-products` aggregation uses `$queryRaw` — Prisma's `groupBy`
  cannot express `SUM(quantity * unit_price)` or the join to products. This is a
  realistic Prisma limitation worth noting in the results.
- Pool sized via `?connection_limit=POOL_SIZE`.
- Node is single-threaded. For a multi-core benchmark run several instances behind
  a load balancer, or note that this is the single-event-loop number.
