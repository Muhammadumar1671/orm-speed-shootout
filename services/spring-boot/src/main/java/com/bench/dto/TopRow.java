package com.bench.dto;

import java.math.BigDecimal;

/** JPQL constructor-expression projection for the aggregation endpoint. */
public record TopRow(
        Integer productId,
        Long totalQuantity,
        BigDecimal totalRevenue,
        Long lineItemCount) {
}
