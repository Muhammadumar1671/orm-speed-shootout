package com.bench.repo;

import com.bench.dto.TopRow;
import com.bench.model.OrderItem;
import java.util.List;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface OrderItemRepository extends JpaRepository<OrderItem, Long> {

    // items + product name for one order (join fetch)
    @Query("select oi from OrderItem oi join fetch oi.product where oi.order.id = :orderId")
    List<OrderItem> findItemsWithProduct(@Param("orderId") Long orderId);

    // aggregation: group by product_id only (fast), names looked up separately
    @Query("""
        select new com.bench.dto.TopRow(
            oi.product.id, sum(oi.quantity), sum(oi.quantity * oi.unitPrice), count(oi))
        from OrderItem oi
        group by oi.product.id
        order by sum(oi.quantity * oi.unitPrice) desc
        """)
    List<TopRow> topProducts(Pageable pageable);
}
