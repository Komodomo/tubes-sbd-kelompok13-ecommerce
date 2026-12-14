-- ==============================================================================
-- OmniStore OMS & Analytics Hub - Database Security Configuration (Rubric Stage 6)
-- Includes:
--   1. Security & Analytics Views (v_customers_public, v_channel_sales_summary)
--   2. Audit Triggers (trg_products_after_update, trg_orders_after_delete)
--   3. RBAC: 3 Roles, 3 MySQL Users, 14 Explicit Privilege Grants
--      (including column-level privilege & WITH GRANT OPTION)
--   4. Least-Privilege Application Account ('omnistore_app'@'%')
--
-- Default MySQL RBAC Account Credentials (for local testing & phpMyAdmin):
--   user_admin    / AdminDb@123     (role_admin)
--   user_operator / OperatorDb@123  (role_operator)
--   user_manager  / ManagerDb@123   (role_manager)
--   omnistore_app / (from .env MYSQL_PASSWORD; fallback: change_me_app_password)
-- ==============================================================================

USE omnistore_db;

-- ==============================================================================
-- 1. DATABASE VIEWS
-- ==============================================================================

-- 1a. Public Customers View: hides sensitive PII (phone_encrypted) and internal
--     marketing metric (customer_acquisition_cost).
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

-- 1b. Channel Sales Summary View: aggregated order count, net sales, and profit
--     grouped by sales_channel and order_status.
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

-- ==============================================================================
-- 2. AUDIT TRIGGERS
-- ==============================================================================

DROP TRIGGER IF EXISTS trg_products_after_update;
DROP TRIGGER IF EXISTS trg_orders_after_delete;

DELIMITER $$

-- 2a. Log unit_price and stock updates on products into audit_logs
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

-- 2b. Log deleted order records into audit_logs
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

-- ==============================================================================
-- 3. ROLE-BASED ACCESS CONTROL (RBAC) — 3 ROLES + 3 USERS + >= 10 GRANTS
-- ==============================================================================

-- Create 3 Roles
CREATE ROLE IF NOT EXISTS 'role_admin', 'role_operator', 'role_manager';

-- Create 3 MySQL Users
CREATE USER IF NOT EXISTS 'user_admin'@'%' IDENTIFIED BY 'AdminDb@123';
CREATE USER IF NOT EXISTS 'user_operator'@'%' IDENTIFIED BY 'OperatorDb@123';
CREATE USER IF NOT EXISTS 'user_manager'@'%' IDENTIFIED BY 'ManagerDb@123';

-- ------------------------------------------------------------------------------
-- Explicit Privilege Grants (14 statements total, exceeding the >= 10 minimum)
-- ------------------------------------------------------------------------------

-- [Grant 1] role_admin: Full DML on omnistore_db with Grant Delegation
GRANT SELECT, INSERT, UPDATE, DELETE ON omnistore_db.* TO 'role_admin' WITH GRANT OPTION;

-- [Grant 2] role_admin: View & Trigger management on omnistore_db
GRANT CREATE VIEW, SHOW VIEW, TRIGGER ON omnistore_db.* TO 'role_admin';

-- [Grant 3] role_operator: Column-level SELECT on products (hides product_cost!)
GRANT SELECT (product_id, product_name, product_category, brand, unit_price, stock, product_rating)
    ON omnistore_db.products TO 'role_operator';

-- [Grant 4] role_operator: Column-level UPDATE on products.stock only
GRANT UPDATE (stock) ON omnistore_db.products TO 'role_operator';

-- [Grant 5] role_operator: SELECT, INSERT, UPDATE on orders (NO DELETE)
GRANT SELECT, INSERT, UPDATE ON omnistore_db.orders TO 'role_operator';

-- [Grant 6] role_operator: SELECT, INSERT, UPDATE on order_items (NO DELETE)
GRANT SELECT, INSERT, UPDATE ON omnistore_db.order_items TO 'role_operator';

-- [Grant 7] role_operator: Read-only access to masked customer view (no phone_encrypted)
GRANT SELECT ON omnistore_db.v_customers_public TO 'role_operator';

-- [Grant 8] role_manager: Read-only access to full products table (including cost for margin analysis)
GRANT SELECT ON omnistore_db.products TO 'role_manager';

-- [Grant 9] role_manager: Read-only access to orders
GRANT SELECT ON omnistore_db.orders TO 'role_manager';

-- [Grant 10] role_manager: Read-only access to order_items
GRANT SELECT ON omnistore_db.order_items TO 'role_manager';

-- [Grant 11] role_manager: Read-only access to masked customer view
GRANT SELECT ON omnistore_db.v_customers_public TO 'role_manager';

-- [Grant 12] role_manager: Read-only access to channel sales summary view
GRANT SELECT ON omnistore_db.v_channel_sales_summary TO 'role_manager';

-- [Grant 13] role_manager: Read-only access to audit_logs
GRANT SELECT ON omnistore_db.audit_logs TO 'role_manager';

-- Assign Roles to Users and Activate by Default
GRANT 'role_admin' TO 'user_admin'@'%';
GRANT 'role_operator' TO 'user_operator'@'%';
GRANT 'role_manager' TO 'user_manager'@'%';

SET DEFAULT ROLE ALL TO
    'user_admin'@'%',
    'user_operator'@'%',
    'user_manager'@'%';

-- ==============================================================================
-- 4. LEAST-PRIVILEGE APPLICATION ACCOUNT ('omnistore_app'@'%')
-- ==============================================================================
-- Note: Docker's MYSQL_USER entrypoint initially grants ALL PRIVILEGES on
-- omnistore_db.* to omnistore_app. We explicitly REVOKE ALL first and grant
-- ONLY DML (SELECT, INSERT, UPDATE, DELETE) — NO DROP, NO ALTER, NO GRANT OPTION.

CREATE USER IF NOT EXISTS 'omnistore_app'@'%' IDENTIFIED BY 'change_me_app_password';
REVOKE ALL PRIVILEGES ON omnistore_db.* FROM 'omnistore_app'@'%';

-- [Grant 14] Dedicated Laravel app account: strict least-privilege DML only
GRANT SELECT, INSERT, UPDATE, DELETE ON omnistore_db.* TO 'omnistore_app'@'%';

FLUSH PRIVILEGES;
