-- ============================================================================
-- seed.sql  —  bulk data generation using generate_series (no app code needed)
--
-- Row counts are passed in as psql variables so the SAME file scales from the
-- 10M working size up to 100M. See db/load.sh for the defaults / how to override.
--
--   :num_categories   :num_products   :num_users   :num_orders   :num_order_items
--
-- Loaded BEFORE secondary indexes + FK constraints exist (see indexes.sql) so
-- the inserts are as fast as possible.
-- ============================================================================

\echo 'Seeding categories...'
INSERT INTO categories (name, slug)
SELECT 'Category ' || g, 'category-' || g
FROM generate_series(1, :num_categories) AS g;

\echo 'Seeding products...'
INSERT INTO products (category_id, name, sku, price, created_at)
SELECT
    1 + floor(random() * :num_categories)::int,
    'Product ' || g,
    'SKU-' || lpad(g::text, 10, '0'),
    round((1 + random() * 1000)::numeric, 2),
    now() - (random() * interval '365 days')
FROM generate_series(1, :num_products) AS g;

\echo 'Seeding users...'
INSERT INTO users (email, full_name, country, created_at)
SELECT
    'user' || g || '@example.com',
    'User Number ' || g,
    (ARRAY['US','GB','DE','FR','IN','BR','JP','CA','AU','NG'])[1 + floor(random() * 10)::int],
    now() - (random() * interval '730 days')
FROM generate_series(1, :num_users) AS g;

\echo 'Seeding orders...'
INSERT INTO orders (user_id, status, total_amount, created_at)
SELECT
    1 + floor(random() * :num_users)::int,
    (ARRAY['pending','paid','shipped','delivered','cancelled'])[1 + floor(random() * 5)::int],
    round((10 + random() * 2000)::numeric, 2),
    now() - (random() * interval '365 days')
FROM generate_series(1, :num_orders) AS g;

\echo 'Seeding order_items (this is the big one)...'
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
SELECT
    1 + floor(random() * :num_orders)::bigint,
    1 + floor(random() * :num_products)::int,
    1 + floor(random() * 5)::int,
    round((5 + random() * 500)::numeric, 2)
FROM generate_series(1, :num_order_items) AS g;

\echo 'Row inserts complete.'
