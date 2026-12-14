-- ==============================================================================
-- OmniStore OMS & Analytics Hub - Security Verification & REVOKE Test Script
-- Rubric Stage 6: Two-Way Privilege Verification (Allowed vs Forbidden)
--
-- How to run:
--   Execute each section while logged in as the indicated MySQL user
--   (via `docker exec -it omnistore_mysql mysql -u <user> -p omnistore_db`
--    or via phpMyAdmin at http://localhost:8081).
-- ==============================================================================

-- ==============================================================================
-- SECTION A: TEST AS `user_operator` (Password: OperatorDb@123 | Role: role_operator)
-- ==============================================================================

-- [A1 - EXPECTED: SUCCEED] Inspect active role and grants
SELECT CURRENT_USER(), CURRENT_ROLE();
SHOW GRANTS;

-- [A2 - EXPECTED: SUCCEED] Column-level SELECT on allowed product columns (NO product_cost)
SELECT product_id, product_name, product_category, brand, unit_price, stock, product_rating
FROM omnistore_db.products
LIMIT 5;

-- [A3 - EXPECTED: FAIL - ERROR 1143 (42000): SELECT command denied for column 'product_cost']
SELECT product_id, product_name, product_cost
FROM omnistore_db.products
LIMIT 5;

-- [A4 - EXPECTED: SUCCEED] Read masked customer view (hides phone_encrypted & CAC)
SELECT * FROM omnistore_db.v_customers_public LIMIT 5;

-- [A5 - EXPECTED: FAIL - ERROR 1142 (42000): SELECT command denied on table 'customers']
SELECT customer_id, phone_encrypted, customer_acquisition_cost
FROM omnistore_db.customers
LIMIT 5;

-- [A6 - EXPECTED: SUCCEED] Update allowed column `stock` (also fires trg_products_after_update)
UPDATE omnistore_db.products
SET stock = stock - 1
WHERE product_id = 'PROD-000001';

-- [A7 - EXPECTED: FAIL - ERROR 1143 (42000): UPDATE command denied for column 'unit_price']
UPDATE omnistore_db.products
SET unit_price = 1.00
WHERE product_id = 'PROD-000001';

-- [A8 - EXPECTED: FAIL - ERROR 1142 (42000): DELETE command denied on table 'orders']
DELETE FROM omnistore_db.orders WHERE order_id = 'ORD-100001';


-- ==============================================================================
-- SECTION B: TEST AS `user_manager` (Password: ManagerDb@123 | Role: role_manager)
-- ==============================================================================

-- [B1 - EXPECTED: SUCCEED] Read aggregated sales analytics view
SELECT * FROM omnistore_db.v_channel_sales_summary;

-- [B2 - EXPECTED: SUCCEED] Read full products table including product_cost for margin analysis
SELECT product_id, product_name, unit_price, product_cost, (unit_price - product_cost) AS gross_margin
FROM omnistore_db.products
LIMIT 5;

-- [B3 - EXPECTED: SUCCEED] Read audit_logs (verifies trigger logged A6 stock update!)
SELECT log_id, table_name, action_type, record_id, changed_by, old_data, new_data, changed_at
FROM omnistore_db.audit_logs
ORDER BY log_id DESC
LIMIT 5;

-- [B4 - EXPECTED: FAIL - ERROR 1142 (42000): UPDATE command denied on table 'products']
UPDATE omnistore_db.products SET stock = 999 WHERE product_id = 'PROD-000001';

-- [B5 - EXPECTED: FAIL - ERROR 1142 (42000): DELETE command denied on table 'orders']
DELETE FROM omnistore_db.orders WHERE order_id = 'ORD-100001';


-- ==============================================================================
-- SECTION C: TEST AS `omnistore_app` (Least-Privilege Laravel Application Account)
-- ==============================================================================

-- [C1 - EXPECTED: SUCCEED] Normal application DML (SELECT / UPDATE)
SHOW GRANTS FOR CURRENT_USER();
SELECT COUNT(*) AS total_orders FROM omnistore_db.orders;

-- [C2 - EXPECTED: FAIL - ERROR 1142 (42000): DROP command denied]
DROP TABLE omnistore_db.audit_logs;

-- [C3 - EXPECTED: FAIL - ERROR 1142 (42000): ALTER command denied]
ALTER TABLE omnistore_db.products ADD COLUMN hack_col VARCHAR(20);


-- ==============================================================================
-- SECTION D: TEST AS `user_admin` (Password: AdminDb@123 | Role: role_admin)
-- ==============================================================================

-- [D1 - EXPECTED: SUCCEED] Trigger test for trg_orders_after_delete
-- Insert a temporary order, then delete it and verify audit_logs captures old_data
INSERT INTO omnistore_db.orders (
    order_id, customer_id, order_date, order_time, order_status,
    sales_channel, payment_method, payment_status, currency,
    shipping_method, warehouse, total_amount
) VALUES (
    'ORD-TEST-DEL-001', 'CUST-000001', '2025-12-01', '10:00:00', 'Cancelled',
    'Website', 'Credit Card', 'Refunded', 'USD',
    'Standard', 'WH-001', 150.00
);

DELETE FROM omnistore_db.orders WHERE order_id = 'ORD-TEST-DEL-001';

-- [D2 - EXPECTED: SUCCEED] Verify trg_orders_after_delete logged the deleted order
SELECT log_id, table_name, action_type, record_id, changed_by, old_data, new_data, changed_at
FROM omnistore_db.audit_logs
WHERE table_name = 'orders' AND action_type = 'DELETE'
ORDER BY log_id DESC
LIMIT 5;

-- [D3 - EXPECTED: SUCCEED] Grant Delegation (WITH GRANT OPTION)
GRANT SELECT ON omnistore_db.v_channel_sales_summary TO 'role_operator';


-- ==============================================================================
-- SECTION E: REVOKE DEMONSTRATION (Run as `root` or `user_admin`)
-- ==============================================================================

-- [E1] Revoke stock UPDATE privilege from role_operator
REVOKE UPDATE (stock) ON omnistore_db.products FROM 'role_operator';
FLUSH PRIVILEGES;

-- [E2] Verify role_operator grants no longer include UPDATE (stock)
SHOW GRANTS FOR 'role_operator';

-- [E3] Re-login as `user_operator` and run:
--      UPDATE omnistore_db.products SET stock = stock - 1 WHERE product_id = 'PROD-000001';
--      EXPECTED: FAIL - ERROR 1142 (42000): UPDATE command denied to user 'user_operator'@'%' for table 'products'

-- [E4 - OPTIONAL RESTORE] Re-grant UPDATE (stock) after screenshot/demo if needed:
-- GRANT UPDATE (stock) ON omnistore_db.products TO 'role_operator';
-- FLUSH PRIVILEGES;
