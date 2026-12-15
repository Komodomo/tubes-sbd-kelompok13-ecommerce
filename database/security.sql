USE omnistore_db;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_customers_public AS
SELECT
    customer_id,
    customer_name,
    customer_age,
    gender,
    customer_segment,
    customer_city,
    customer_state,
    customer_country,
    region,
    customer_postal_code,
    created_at
FROM customers;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_channel_sales_summary AS
SELECT
    o.sales_channel,
    o.order_status,
    COUNT(DISTINCT o.order_id) AS total_orders,
    COALESCE(SUM(oi.quantity), 0) AS total_units_sold,
    ROUND(COALESCE(SUM(oi.net_sales), 0), 2) AS total_net_sales,
    ROUND(COALESCE(SUM(oi.profit), 0), 2) AS total_profit
FROM orders o
LEFT JOIN order_items oi ON oi.order_id = o.order_id
GROUP BY o.sales_channel, o.order_status;

DROP TRIGGER IF EXISTS trg_products_after_update;
DROP TRIGGER IF EXISTS trg_orders_after_delete;

DELIMITER $$

CREATE TRIGGER trg_products_after_update
AFTER UPDATE ON products
FOR EACH ROW
BEGIN
    IF OLD.unit_price <> NEW.unit_price OR OLD.stock <> NEW.stock THEN
        INSERT INTO audit_logs (
            table_name,
            action_type,
            record_id,
            changed_by,
            old_data,
            new_data
        ) VALUES (
            'products',
            'UPDATE',
            NEW.product_id,
            CURRENT_USER(),
            JSON_OBJECT(
                'unit_price', OLD.unit_price,
                'stock', OLD.stock
            ),
            JSON_OBJECT(
                'unit_price', NEW.unit_price,
                'stock', NEW.stock
            )
        );
    END IF;
END$$

CREATE TRIGGER trg_orders_after_delete
AFTER DELETE ON orders
FOR EACH ROW
BEGIN
    INSERT INTO audit_logs (
        table_name,
        action_type,
        record_id,
        changed_by,
        old_data,
        new_data
    ) VALUES (
        'orders',
        'DELETE',
        OLD.order_id,
        CURRENT_USER(),
        JSON_OBJECT(
            'order_id', OLD.order_id,
            'customer_id', OLD.customer_id,
            'order_date', OLD.order_date,
            'order_status', OLD.order_status,
            'sales_channel', OLD.sales_channel,
            'total_amount', OLD.total_amount
        ),
        NULL
    );
END$$

DELIMITER ;

CREATE ROLE IF NOT EXISTS 'role_admin', 'role_operator', 'role_manager';

CREATE USER IF NOT EXISTS 'user_admin'@'%' IDENTIFIED BY 'AdminDb@123';
CREATE USER IF NOT EXISTS 'user_operator'@'%' IDENTIFIED BY 'OperatorDb@123';
CREATE USER IF NOT EXISTS 'user_manager'@'%' IDENTIFIED BY 'ManagerDb@123';

GRANT SELECT, INSERT, UPDATE, DELETE ON omnistore_db.* TO 'role_admin' WITH GRANT OPTION;
GRANT CREATE VIEW, SHOW VIEW, TRIGGER ON omnistore_db.* TO 'role_admin';

GRANT SELECT (product_id, product_name, product_category, brand, unit_price, stock, product_rating)
    ON omnistore_db.products TO 'role_operator';
GRANT UPDATE (stock) ON omnistore_db.products TO 'role_operator';
GRANT SELECT, INSERT, UPDATE ON omnistore_db.orders TO 'role_operator';
GRANT SELECT, INSERT, UPDATE ON omnistore_db.order_items TO 'role_operator';
GRANT SELECT ON omnistore_db.v_customers_public TO 'role_operator';

GRANT SELECT ON omnistore_db.products TO 'role_manager';
GRANT SELECT ON omnistore_db.orders TO 'role_manager';
GRANT SELECT ON omnistore_db.order_items TO 'role_manager';
GRANT SELECT ON omnistore_db.v_customers_public TO 'role_manager';
GRANT SELECT ON omnistore_db.v_channel_sales_summary TO 'role_manager';
GRANT SELECT ON omnistore_db.audit_logs TO 'role_manager';

GRANT 'role_admin' TO 'user_admin'@'%';
GRANT 'role_operator' TO 'user_operator'@'%';
GRANT 'role_manager' TO 'user_manager'@'%';

SET DEFAULT ROLE ALL TO
    'user_admin'@'%',
    'user_operator'@'%',
    'user_manager'@'%';

CREATE USER IF NOT EXISTS 'omnistore_app'@'%' IDENTIFIED BY 'change_me_app_password';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'omnistore_app'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON omnistore_db.* TO 'omnistore_app'@'%';

FLUSH PRIVILEGES;
