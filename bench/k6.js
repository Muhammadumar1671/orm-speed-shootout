// Optional k6 script (brew install k6). Benchmarks ONE service at a time.
//
//   BASE_URL=http://127.0.0.1:8004 ORDERS_MAX=2000000 k6 run bench/k6.js
//
// Reports k6's own latency percentiles per scenario (tag: name).
import http from "k6/http";
import { check } from "k6";

const BASE = __ENV.BASE_URL || "http://127.0.0.1:8001";
const ORDERS_MAX = Number(__ENV.ORDERS_MAX || 2000000);

export const options = {
  scenarios: {
    point_lookup: { executor: "constant-vus", vus: 50, duration: "15s", exec: "pointLookup", startTime: "0s" },
    list_paginated: { executor: "constant-vus", vus: 50, duration: "15s", exec: "listPaginated", startTime: "16s" },
    aggregation: { executor: "constant-vus", vus: 50, duration: "15s", exec: "aggregation", startTime: "32s" },
  },
  thresholds: {
    "http_req_duration{name:point_lookup}": ["p(95)<1000"],
  },
};

export function pointLookup() {
  const id = 1 + Math.floor(Math.random() * ORDERS_MAX);
  const res = http.get(`${BASE}/orders/${id}`, { tags: { name: "point_lookup" } });
  check(res, { "200": (r) => r.status === 200 });
}

export function listPaginated() {
  const offset = Math.floor(Math.random() * 1000);
  const res = http.get(`${BASE}/orders?status=paid&limit=50&offset=${offset}`, { tags: { name: "list_paginated" } });
  check(res, { "200": (r) => r.status === 200 });
}

export function aggregation() {
  const res = http.get(`${BASE}/stats/top-products?limit=10`, { tags: { name: "aggregation" } });
  check(res, { "200": (r) => r.status === 200 });
}
