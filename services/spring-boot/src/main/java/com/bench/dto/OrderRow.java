package com.bench.dto;

import java.math.BigDecimal;
import java.time.OffsetDateTime;

/** JPQL constructor-expression projection for the list endpoint. */
public record OrderRow(
        Long id,
        String status,
        BigDecimal totalAmount,
        OffsetDateTime createdAt,
        String userEmail,
        Long itemCount) {
}
