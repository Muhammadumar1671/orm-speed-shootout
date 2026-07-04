// Node + Prisma + Fastify service. Implements bench/CONTRACT.md.
import Fastify from "fastify";
import { PrismaClient } from "@prisma/client";

const PORT = Number(process.env.NODE_PORT || 8003);
const POOL_SIZE = Number(process.env.POOL_SIZE || 20);

// Size Prisma's pool like the other stacks via the connection_limit param.
const rawUrl = process.env.DATABASE_URL || "postgresql://umar@localhost:5432/orm_bench";
const url = new URL(rawUrl);
url.searchParams.set("connection_limit", String(POOL_SIZE));

const prisma = new PrismaClient({ datasources: { db: { url: url.toString() } } });
const app = Fastify({ logger: false });

const money = (d) => d.toString(); // Prisma.Decimal -> "1234.56"

app.get("/health", async () => ({ status: "ok" }));

app.get("/orders/:id", async (req, reply) => {
  const order = await prisma.order.findUnique({
    where: { id: BigInt(req.params.id) },
    include: {
      user: true,
      items: { include: { product: { select: { name: true } } } },
    },
  });
  if (!order) return reply.code(404).send({ detail: "order not found" });

  return {
    id: Number(order.id),
    status: order.status,
    total_amount: money(order.total_amount),
    created_at: order.created_at.toISOString(),
    user: {
      id: order.user.id,
      email: order.user.email,
      full_name: order.user.full_name,
      country: order.user.country,
    },
    items: order.items.map((it) => ({
      id: Number(it.id),
      product_id: it.product_id,
      product_name: it.product.name,
      quantity: it.quantity,
      unit_price: money(it.unit_price),
    })),
  };
});

app.get("/orders", async (req) => {
  const status = req.query.status;
  const limit = Math.min(Number(req.query.limit ?? 50), 200);
  const offset = Number(req.query.offset ?? 0);

  // NOTE: Prisma's `_count: { select: { items } }` pre-aggregates the ENTIRE
  // order_items table (2M groups) on every request — ~2s here, and it times out
  // under load. So we do the idiomatic two-step: page the orders, then count
  // items for just those <=50 ids. Equivalent to the correlated subquery the
  // other stacks use.
  const rows = await prisma.order.findMany({
    where: status ? { status } : {},
    orderBy: { created_at: "desc" },
    take: limit,
    skip: offset,
    select: {
      id: true,
      status: true,
      total_amount: true,
      created_at: true,
      user: { select: { email: true } },
    },
  });

  const ids = rows.map((o) => o.id);
  const counts = await prisma.orderItem.groupBy({
    by: ["order_id"],
    where: { order_id: { in: ids } },
    _count: { _all: true },
  });
  const countMap = new Map(counts.map((c) => [c.order_id, c._count._all]));

  const orders = rows.map((o) => ({
    id: Number(o.id),
    status: o.status,
    total_amount: money(o.total_amount),
    created_at: o.created_at.toISOString(),
    user_email: o.user.email,
    item_count: countMap.get(o.id) ?? 0,
  }));
  return { limit, offset, count: orders.length, orders };
});

app.get("/stats/top-products", async (req) => {
  const limit = Math.min(Number(req.query.limit ?? 10), 100);
  // Prisma groupBy can't express SUM(qty*price) or ORDER BY it, so this endpoint
  // uses $queryRaw — a realistic Prisma escape hatch for analytics. Aggregate by
  // product_id only (fast), then join names on the top N.
  const rows = await prisma.$queryRaw`
    SELECT a.product_id,
           p.name              AS product_name,
           a.total_quantity,
           a.total_revenue,
           a.line_item_count
      FROM (
        SELECT product_id,
               SUM(quantity)              AS total_quantity,
               SUM(quantity * unit_price) AS total_revenue,
               COUNT(*)                   AS line_item_count
          FROM order_items
         GROUP BY product_id
         ORDER BY total_revenue DESC
         LIMIT ${limit}
      ) a
      JOIN products p ON p.id = a.product_id
     ORDER BY a.total_revenue DESC`;

  return {
    top_products: rows.map((r) => ({
      product_id: r.product_id,
      product_name: r.product_name,
      total_quantity: Number(r.total_quantity),
      total_revenue: r.total_revenue.toString(),
      line_item_count: Number(r.line_item_count),
    })),
  };
});

app.listen({ port: PORT, host: "0.0.0.0" }).then(() => {
  console.log(`node-prisma listening on ${PORT} (pool=${POOL_SIZE})`);
});
