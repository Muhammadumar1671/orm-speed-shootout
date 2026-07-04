-- ============================================================================
-- schema.sql  —  e-commerce domain used by all 5 tech-stack services
--
-- Tables are created with PRIMARY KEYS ONLY here. Foreign-key constraints and
-- secondary indexes are added AFTER bulk load (see indexes.sql) so the 10M-row
-- COPY/INSERT in seed.sql runs at full speed.
-- ============================================================================

DROP TABLE IF EXISTS order_items CASCADE;
DROP TABLE IF EXISTS orders      CASCADE;
DROP TABLE IF EXISTS products    CASCADE;
DROP TABLE IF EXISTS categories  CASCADE;
DROP TABLE IF EXISTS users       CASCADE;

CREATE TABLE categories (
    id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name  TEXT NOT NULL,
    slug  TEXT NOT NULL
);

CREATE TABLE products (
    id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_id INT            NOT NULL,
    name        TEXT           NOT NULL,
    sku         TEXT           NOT NULL,
    price       NUMERIC(10,2)  NOT NULL,
    created_at  TIMESTAMPTZ    NOT NULL DEFAULT now()
);

CREATE TABLE users (
    id         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email      TEXT        NOT NULL,
    full_name  TEXT        NOT NULL,
    country    CHAR(2)     NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE orders (
    id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id      INT           NOT NULL,
    status       TEXT          NOT NULL,
    total_amount NUMERIC(12,2) NOT NULL,
    created_at   TIMESTAMPTZ   NOT NULL DEFAULT now()
);

-- The big one — target 10M rows (100M when scaled up).
CREATE TABLE order_items (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id   BIGINT        NOT NULL,
    product_id INT           NOT NULL,
    quantity   INT           NOT NULL,
    unit_price NUMERIC(10,2) NOT NULL
);
