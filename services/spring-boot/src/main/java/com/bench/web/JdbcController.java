package com.bench.web;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * Raw-JDBC baseline (no Hibernate) — same contract, under /jdbc/*.
 * Lets us measure how much of Spring Boot's cost is Hibernate hydration vs the
 * driver + HTTP floor. This is the Spring analogue of Django's .values() experiment.
 */
@RestController
public class JdbcController {

    private final JdbcTemplate jdbc;

    public JdbcController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/jdbc/orders/{id}")
    public ResponseEntity<?> getOrder(@PathVariable long id) {
        List<Map<String, Object>> head = jdbc.query(
                "select o.id, o.status, o.total_amount, o.created_at, "
                + "u.id uid, u.email, u.full_name, u.country "
                + "from orders o join users u on u.id = o.user_id where o.id = ?",
                (rs, i) -> {
                    Map<String, Object> m = new LinkedHashMap<>();
                    m.put("id", rs.getLong("id"));
                    m.put("status", rs.getString("status"));
                    m.put("total_amount", rs.getBigDecimal("total_amount").toPlainString());
                    m.put("created_at", rs.getObject("created_at", OffsetDateTime.class).toString());
                    Map<String, Object> u = new LinkedHashMap<>();
                    u.put("id", rs.getInt("uid"));
                    u.put("email", rs.getString("email"));
                    u.put("full_name", rs.getString("full_name"));
                    u.put("country", rs.getString("country"));
                    m.put("user", u);
                    return m;
                }, id);

        if (head.isEmpty()) {
            return ResponseEntity.status(404).body(Map.of("detail", "order not found"));
        }
        Map<String, Object> body = head.get(0);

        List<Map<String, Object>> items = jdbc.query(
                "select oi.id, oi.product_id, p.name pname, oi.quantity, oi.unit_price "
                + "from order_items oi join products p on p.id = oi.product_id where oi.order_id = ?",
                (rs, i) -> {
                    Map<String, Object> m = new LinkedHashMap<>();
                    m.put("id", rs.getLong("id"));
                    m.put("product_id", rs.getInt("product_id"));
                    m.put("product_name", rs.getString("pname"));
                    m.put("quantity", rs.getInt("quantity"));
                    m.put("unit_price", rs.getBigDecimal("unit_price").toPlainString());
                    return m;
                }, id);
        body.put("items", items);
        return ResponseEntity.ok(body);
    }

    @GetMapping("/jdbc/orders")
    public Map<String, Object> listOrders(
            @RequestParam(required = false) String status,
            @RequestParam(defaultValue = "50") int limit,
            @RequestParam(defaultValue = "0") int offset) {
        int lim = Math.min(Math.max(limit, 1), 200);
        int off = Math.max(offset, 0);

        StringBuilder sql = new StringBuilder(
                "select o.id, o.status, o.total_amount, o.created_at, u.email, "
                + "(select count(*) from order_items oi where oi.order_id = o.id) item_count "
                + "from orders o join users u on u.id = o.user_id ");
        List<Object> args = new ArrayList<>();
        if (status != null) {
            sql.append("where o.status = ? ");
            args.add(status);
        }
        sql.append("order by o.created_at desc limit ? offset ?");
        args.add(lim);
        args.add(off);

        List<Map<String, Object>> rows = jdbc.query(sql.toString(), (rs, i) -> {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("id", rs.getLong("id"));
            m.put("status", rs.getString("status"));
            m.put("total_amount", rs.getBigDecimal("total_amount").toPlainString());
            m.put("created_at", rs.getObject("created_at", OffsetDateTime.class).toString());
            m.put("user_email", rs.getString("email"));
            m.put("item_count", rs.getLong("item_count"));
            return m;
        }, args.toArray());

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("limit", lim);
        body.put("offset", off);
        body.put("count", rows.size());
        body.put("orders", rows);
        return body;
    }

    @GetMapping("/jdbc/stats/top-products")
    public Map<String, Object> topProducts(@RequestParam(defaultValue = "10") int limit) {
        int lim = Math.min(Math.max(limit, 1), 100);

        List<Object[]> agg = jdbc.query(
                "select product_id, sum(quantity) tq, sum(quantity * unit_price) tr, count(*) lic "
                + "from order_items group by product_id order by tr desc limit ?",
                (rs, i) -> new Object[]{
                    rs.getInt("product_id"), rs.getLong("tq"), rs.getBigDecimal("tr"), rs.getLong("lic")
                }, lim);

        List<Integer> ids = agg.stream().map(a -> (Integer) a[0]).collect(Collectors.toList());
        Map<Integer, String> names = new HashMap<>();
        if (!ids.isEmpty()) {
            String ph = ids.stream().map(x -> "?").collect(Collectors.joining(","));
            jdbc.query("select id, name from products where id in (" + ph + ")", (rs, i) -> {
                names.put(rs.getInt("id"), rs.getString("name"));
                return null;
            }, ids.toArray());
        }

        List<Map<String, Object>> out = new ArrayList<>(agg.size());
        for (Object[] a : agg) {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("product_id", a[0]);
            m.put("product_name", names.get((Integer) a[0]));
            m.put("total_quantity", a[1]);
            m.put("total_revenue", ((BigDecimal) a[2]).toPlainString());
            m.put("line_item_count", a[3]);
            out.add(m);
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("top_products", out);
        return body;
    }
}
