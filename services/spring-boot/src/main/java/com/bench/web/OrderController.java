package com.bench.web;

import com.bench.dto.OffsetLimit;
import com.bench.dto.OrderRow;
import com.bench.model.Order;
import com.bench.model.OrderItem;
import com.bench.repo.OrderItemRepository;
import com.bench.repo.OrderRepository;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.http.ResponseEntity;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class OrderController {

    private final OrderRepository orders;
    private final OrderItemRepository items;

    public OrderController(OrderRepository orders, OrderItemRepository items) {
        this.orders = orders;
        this.items = items;
    }

    @GetMapping("/health")
    public Map<String, Object> health() {
        return Map.of("status", "ok");
    }

    @GetMapping("/orders/{id}")
    @Transactional(readOnly = true)
    public ResponseEntity<?> getOrder(@PathVariable long id) {
        Order o = orders.findWithUser(id).orElse(null);
        if (o == null) {
            return ResponseEntity.status(404).body(Map.of("detail", "order not found"));
        }
        List<OrderItem> its = items.findItemsWithProduct(id);

        Map<String, Object> user = new LinkedHashMap<>();
        user.put("id", o.getUser().getId());
        user.put("email", o.getUser().getEmail());
        user.put("full_name", o.getUser().getFullName());
        user.put("country", o.getUser().getCountry());

        List<Map<String, Object>> itemList = new ArrayList<>(its.size());
        for (OrderItem it : its) {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("id", it.getId());
            m.put("product_id", it.getProduct().getId());
            m.put("product_name", it.getProduct().getName());
            m.put("quantity", it.getQuantity());
            m.put("unit_price", it.getUnitPrice().toPlainString());
            itemList.add(m);
        }

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("id", o.getId());
        body.put("status", o.getStatus());
        body.put("total_amount", o.getTotalAmount().toPlainString());
        body.put("created_at", o.getCreatedAt().toString());
        body.put("user", user);
        body.put("items", itemList);
        return ResponseEntity.ok(body);
    }

    @GetMapping("/orders")
    @Transactional(readOnly = true)
    public Map<String, Object> listOrders(
            @RequestParam(required = false) String status,
            @RequestParam(defaultValue = "50") int limit,
            @RequestParam(defaultValue = "0") int offset) {
        int lim = Math.min(Math.max(limit, 1), 200);
        int off = Math.max(offset, 0);

        List<OrderRow> rows = orders.listOrders(status, new OffsetLimit(off, lim));
        List<Map<String, Object>> out = new ArrayList<>(rows.size());
        for (OrderRow r : rows) {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("id", r.id());
            m.put("status", r.status());
            m.put("total_amount", r.totalAmount().toPlainString());
            m.put("created_at", r.createdAt().toString());
            m.put("user_email", r.userEmail());
            m.put("item_count", r.itemCount());
            out.add(m);
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("limit", lim);
        body.put("offset", off);
        body.put("count", out.size());
        body.put("orders", out);
        return body;
    }
}
