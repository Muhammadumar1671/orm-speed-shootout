package com.bench.repo;

import com.bench.dto.OrderRow;
import com.bench.model.Order;
import java.util.List;
import java.util.Optional;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface OrderRepository extends JpaRepository<Order, Long> {

    // point lookup: order + user in one query (join fetch)
    @Query("select o from Order o join fetch o.user where o.id = :id")
    Optional<Order> findWithUser(@Param("id") Long id);

    // list: DTO projection with correlated item-count subquery
    @Query("""
        select new com.bench.dto.OrderRow(
            o.id, o.status, o.totalAmount, o.createdAt, u.email,
            (select count(oi) from OrderItem oi where oi.order = o))
        from Order o join o.user u
        where (:status is null or o.status = :status)
        order by o.createdAt desc
        """)
    List<OrderRow> listOrders(@Param("status") String status, Pageable pageable);
}
