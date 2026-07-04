-- ============================================================================
-- indexes.sql  —  run AFTER seed.sql. Adds FK constraints, secondary indexes,
-- and refreshes planner statistics. Doing this post-load keeps the bulk insert
-- fast and builds each index in a single pass.
-- ============================================================================

\echo 'Adding foreign key constraints...'
ALTER TABLE products    ADD CONSTRAINT fk_products_category  FOREIGN KEY (category_id) REFERENCES categories(id);
ALTER TABLE orders      ADD CONSTRAINT fk_orders_user        FOREIGN KEY (user_id)     REFERENCES users(id);
ALTER TABLE order_items ADD CONSTRAINT fk_items_order        FOREIGN KEY (order_id)    REFERENCES orders(id);
ALTER TABLE order_items ADD CONSTRAINT fk_items_product      FOREIGN KEY (product_id)  REFERENCES products(id);

\echo 'Building secondary indexes...'
CREATE UNIQUE INDEX idx_users_email        ON users (email);
CREATE UNIQUE INDEX idx_products_sku       ON products (sku);
CREATE        INDEX idx_products_category  ON products (category_id);
CREATE        INDEX idx_orders_user        ON orders (user_id);
CREATE        INDEX idx_orders_status      ON orders (status);
CREATE        INDEX idx_orders_created_at  ON orders (created_at DESC);
CREATE        INDEX idx_items_order        ON order_items (order_id);
CREATE        INDEX idx_items_product      ON order_items (product_id);

\echo 'Analyzing tables...'
ANALYZE categories;
ANALYZE products;
ANALYZE users;
ANALYZE orders;
ANALYZE order_items;

\echo 'Index build complete.'
