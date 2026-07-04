# Spring Boot service — Spring Data JPA / Hibernate

Requires JDK 17+ (you have 21) and Maven (you have 3.9).

```bash
cd services/spring-boot
mvn -q -DskipTests package        # first build downloads Spring/Hibernate (~1-2 min)

export SPRING_DATASOURCE_URL="jdbc:postgresql://localhost:5432/orm_bench"
export SPRING_DATASOURCE_USERNAME="umar"
export POOL_SIZE=50
export SPRING_PORT=8006

java -jar target/orm-bench-spring.jar
```

- ORM: Spring Data JPA on Hibernate. `join fetch` for the nested `/orders/:id`, a JPQL
  constructor-expression + correlated subquery for the list, and JPQL `group by product.id`
  + `sum()` for the aggregation (names looked up on the top N).
- Driver: PostgreSQL JDBC + HikariCP pool (`maximum-pool-size = POOL_SIZE`).
- Server: embedded Tomcat, thread-per-request. JVM is JIT-compiled and multicore in a
  single process (no GIL) — one process uses all cores, like Go.
- Money serialized as strings (`BigDecimal.toPlainString()`); `ddl-auto=none` (tables exist).
- The JVM needs warm-up — the benchmark's warm-up window matters more here than elsewhere.
