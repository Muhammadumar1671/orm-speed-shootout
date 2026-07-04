package com.bench.web;

import com.bench.dto.TopRow;
import com.bench.model.Product;
import com.bench.repo.OrderItemRepository;
import com.bench.repo.ProductRepository;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.data.domain.PageRequest;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class StatsController {

    private final OrderItemRepository items;
    private final ProductRepository products;

    public StatsController(OrderItemRepository items, ProductRepository products) {
        this.items = items;
        this.products = products;
    }

    @GetMapping("/stats/top-products")
    @Transactional(readOnly = true)
    public Map<String, Object> topProducts(@RequestParam(defaultValue = "10") int limit) {
        int lim = Math.min(Math.max(limit, 1), 100);
        List<TopRow> rows = items.topProducts(PageRequest.of(0, lim));

        List<Integer> ids = new ArrayList<>(rows.size());
        for (TopRow r : rows) {
            ids.add(r.productId());
        }
        Map<Integer, String> names = new HashMap<>();
        for (Product p : products.findAllById(ids)) {
            names.put(p.getId(), p.getName());
        }

        List<Map<String, Object>> out = new ArrayList<>(rows.size());
        for (TopRow r : rows) {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("product_id", r.productId());
            m.put("product_name", names.get(r.productId()));
            m.put("total_quantity", r.totalQuantity());
            m.put("total_revenue", r.totalRevenue().toPlainString());
            m.put("line_item_count", r.lineItemCount());
            out.add(m);
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("top_products", out);
        return body;
    }
}
