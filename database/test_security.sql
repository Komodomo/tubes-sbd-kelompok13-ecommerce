-- Test as user_operator (OperatorDb@123)
SELECT CURRENT_USER(), CURRENT_ROLE();
SHOW GRANTS;
SELECT product_id, product_name, product_category, brand, unit_price, stock, product_rating FROM omnistore_db.products LIMIT 5;
SELECT product_id, product_name, product_cost FROM omnistore_db.products LIMIT 5;
SELECT * FROM omnistore_db.v_customers_public LIMIT 5;
SELECT customer_id, phone_encrypted, customer_acquisition_cost FROM omnistore_db.customers LIMIT 5;
UPDATE omnistore_db.products SET stock = stock - 1 WHERE product_id = 'PROD-000001';
UPDATE omnistore_db.products SET unit_price = 1.00 WHERE product_id = 'PROD-000001';
DELETE FROM omnistore_db.orders WHERE order_id = 'ORD-100001';

-- Test as user_manager (ManagerDb@123)
SELECT * FROM omnistore_db.v_channel_sales_summary;
SELECT product_id, product_name, unit_price, product_cost, (unit_price - product_cost) AS gross_margin FROM omnistore_db.products LIMIT 5;
SELECT log_id, table_name, action_type, record_id, changed_by, old_data, new_data, changed_at FROM omnistore_db.audit_logs ORDER BY log_id DESC LIMIT 5;
UPDATE omnistore_db.products SET stock = 999 WHERE product_id = 'PROD-000001';
DELETE FROM omnistore_db.orders WHERE order_id = 'ORD-100001';

-- Test as omnistore_app
SHOW GRANTS FOR CURRENT_USER();
SELECT COUNT(*) AS total_orders FROM omnistore_db.orders;
DROP TABLE omnistore_db.audit_logs;
ALTER TABLE omnistore_db.products ADD COLUMN hack_col VARCHAR(20);

-- Test as user_admin (AdminDb@123)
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
SELECT log_id, table_name, action_type, record_id, changed_by, old_data, new_data, changed_at
FROM omnistore_db.audit_logs
WHERE table_name = 'orders' AND action_type = 'DELETE'
ORDER BY log_id DESC
LIMIT 5;
GRANT SELECT ON omnistore_db.v_channel_sales_summary TO 'role_operator';

-- REVOKE demo (run as root or user_admin)
REVOKE UPDATE (stock) ON omnistore_db.products FROM 'role_operator';
FLUSH PRIVILEGES;
SHOW GRANTS FOR 'role_operator';
