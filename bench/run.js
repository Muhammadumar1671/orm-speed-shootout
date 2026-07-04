#!/usr/bin/env node
// Load runner for the ORM shootout. Designed for STANDALONE runs: one service is
// up at a time (see run-standalone.sh), so each stack gets uncontended DB access.
// Results accumulate into a JSON file so the final summary compares all of them.
//
// Usage:
//   ONLY=node node bench/run.js         # benchmark whichever listed service is up
//   node bench/run.js --summary         # print the combined table from results so far
//
// Env knobs:
//   CONCURRENCY       in-flight reqs for point/list scenarios (default 50)
//   AGG_CONCURRENCY   in-flight reqs for the DB-bound aggregation (default 8)
//   WARMUP_MS         discarded warm-up window                 (default 3000)
//   DURATION_MS       measured window                          (default 8000)
//   REQ_TIMEOUT_MS    per-request timeout                      (default 20000)
//   ORDERS_MAX        highest order id in the DB               (default 2000000)
//   ONLY              comma list of service keys to run
//   BENCH_OUT         results json path                        (default bench/results.json)

import fs from "node:fs";

const CONCURRENCY = Number(process.env.CONCURRENCY || 50);
const AGG_CONCURRENCY = Number(process.env.AGG_CONCURRENCY || 4); // agg is ~1.6s/req, DB-bound
const WARMUP_MS = Number(process.env.WARMUP_MS || 3000);
const DURATION_MS = Number(process.env.DURATION_MS || 8000);
const REQ_TIMEOUT_MS = Number(process.env.REQ_TIMEOUT_MS || 30000);
const ORDERS_MAX = Number(process.env.ORDERS_MAX || 2000000);
const BENCH_OUT = process.env.BENCH_OUT || new URL("./results.json", import.meta.url).pathname;
const ONLY = (process.env.ONLY || "").split(",").map((s) => s.trim()).filter(Boolean);

const SERVICES = [
  { key: "django", name: "Django (Django ORM)", port: process.env.DJANGO_PORT || 8001 },
  { key: "fastapi", name: "FastAPI (SQLAlchemy)", port: process.env.FASTAPI_PORT || 8002 },
  { key: "node", name: "Node (Prisma)", port: process.env.NODE_PORT || 8003 },
  { key: "go", name: "Go (GORM)", port: process.env.GO_PORT || 8004 },
  { key: "ruby", name: "Ruby (ActiveRecord)", port: process.env.RUBY_PORT || 8005 },
  { key: "spring", name: "Spring Boot (JPA)", port: process.env.SPRING_PORT || 8006 },
];

const randOrderId = () => 1 + Math.floor(Math.random() * ORDERS_MAX);
const randOffset = () => Math.floor(Math.random() * 1000);

const SCENARIOS = [
  { key: "point_lookup", label: "GET /orders/:id", conc: CONCURRENCY, url: (b) => `${b}/orders/${randOrderId()}` },
  { key: "list_paginated", label: "GET /orders?status&limit&offset", conc: CONCURRENCY, url: (b) => `${b}/orders?status=paid&limit=50&offset=${randOffset()}` },
  { key: "aggregation", label: "GET /stats/top-products", conc: AGG_CONCURRENCY, url: (b) => `${b}/stats/top-products?limit=10` },
];

const percentile = (sorted, p) =>
  sorted.length === 0 ? 0 : sorted[Math.min(sorted.length - 1, Math.floor((p / 100) * sorted.length))];
const f = (n, d = 1) => n.toFixed(d);

async function isUp(base) {
  try {
    return (await fetch(`${base}/health`, { signal: AbortSignal.timeout(1500) })).ok;
  } catch {
    return false;
  }
}

async function runScenario(urlFn, concurrency) {
  const latencies = [];
  let errors = 0;
  const start = performance.now();
  const endWarmup = start + WARMUP_MS;
  const endMeasure = endWarmup + DURATION_MS;

  async function worker() {
    while (performance.now() < endMeasure) {
      const t0 = performance.now();
      try {
        const res = await fetch(urlFn(), { signal: AbortSignal.timeout(REQ_TIMEOUT_MS) });
        await res.arrayBuffer(); // drain body — serialization cost counts
        if (res.status >= 500) errors++;
      } catch {
        errors++;
      }
      const t1 = performance.now();
      if (t1 >= endWarmup && t1 < endMeasure) latencies.push(t1 - t0);
    }
  }

  await Promise.all(Array.from({ length: concurrency }, worker));
  latencies.sort((a, b) => a - b);
  return {
    count: latencies.length,
    rps: latencies.length / (DURATION_MS / 1000),
    p50: percentile(latencies, 50),
    p95: percentile(latencies, 95),
    p99: percentile(latencies, 99),
    errors,
  };
}

function loadResults() {
  try {
    return JSON.parse(fs.readFileSync(BENCH_OUT, "utf8"));
  } catch {
    return { meta: {}, services: {} };
  }
}

const HEADER = "  " + "service".padEnd(24) + "req/s".padStart(10) + "p50 ms".padStart(10) + "p95 ms".padStart(10) + "p99 ms".padStart(10) + "errors".padStart(9);
const row = (name, st) =>
  "  " + name.padEnd(24) + f(st.rps, 0).padStart(10) + f(st.p50).padStart(10) + f(st.p95).padStart(10) + f(st.p99).padStart(10) + String(st.errors).padStart(9);

function printSummary() {
  const data = loadResults();
  const keys = Object.keys(data.services);
  if (keys.length === 0) return console.log("\nNo results yet. Run the benchmark first.\n");
  console.log(`\n===== ORM SHOOTOUT SUMMARY =====`);
  console.log(`config: conc=${CONCURRENCY} agg_conc=${AGG_CONCURRENCY} warmup=${WARMUP_MS}ms measure=${DURATION_MS}ms orders_max=${ORDERS_MAX}\n`);
  for (const sc of SCENARIOS) {
    console.log(`### ${sc.label}`);
    console.log(HEADER);
    const ranked = keys
      .filter((k) => data.services[k][sc.key])
      .map((k) => ({ name: data.services[k].name, st: data.services[k][sc.key] }))
      .sort((a, b) => b.st.rps - a.st.rps);
    for (const r of ranked) console.log(row(r.name, r.st));
    console.log("");
  }
  console.log("=== Winners (highest req/s) ===");
  for (const sc of SCENARIOS) {
    const ranked = keys
      .filter((k) => data.services[k][sc.key])
      .map((k) => ({ name: data.services[k].name.split(" ")[0], rps: data.services[k][sc.key].rps }))
      .sort((a, b) => b.rps - a.rps);
    console.log(`  ${sc.label.padEnd(34)} ` + ranked.map((r, i) => `${i + 1}. ${r.name} (${f(r.rps, 0)})`).join("   "));
  }
  console.log("");
}

async function main() {
  if (process.argv.includes("--summary")) return printSummary();

  const targets = SERVICES.filter((s) => ONLY.length === 0 || ONLY.includes(s.key));
  const data = loadResults();
  data.meta = { concurrency: CONCURRENCY, agg_concurrency: AGG_CONCURRENCY, warmup_ms: WARMUP_MS, duration_ms: DURATION_MS, orders_max: ORDERS_MAX };

  for (const svc of targets) {
    const base = `http://127.0.0.1:${svc.port}`;
    if (!(await isUp(base))) {
      console.log(`  · ${svc.name} not up on :${svc.port} — skipping`);
      continue;
    }
    console.log(`\n>>> ${svc.name}  (:${svc.port})`);
    data.services[svc.key] = { name: svc.name };
    for (const sc of SCENARIOS) {
      const st = await runScenario(() => sc.url(base), sc.conc);
      data.services[svc.key][sc.key] = st;
      console.log(`  ${sc.label.padEnd(34)} ${f(st.rps, 0).padStart(7)} req/s   p50 ${f(st.p50)}ms   p95 ${f(st.p95)}ms   p99 ${f(st.p99)}ms   err ${st.errors}`);
    }
    fs.writeFileSync(BENCH_OUT, JSON.stringify(data, null, 2));
  }
  console.log(`\nResults written to ${BENCH_OUT}. Run 'node bench/run.js --summary' for the combined table.`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
