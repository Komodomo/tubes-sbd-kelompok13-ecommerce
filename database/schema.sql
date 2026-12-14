-- ==============================================================================
-- OmniStore OMS & Analytics Hub - Normalized Database Schema (MySQL 8.0 / InnoDB)
-- Tugas Besar Sistem Basis Data - Kelompok 13
-- ==============================================================================

CREATE DATABASE IF NOT EXISTS omnistore_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE omnistore_db;

SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;

-- Drop in reverse dependency order for clean re-initialization
DROP TABLE IF EXISTS personal_access_tokens;
DROP TABLE IF EXISTS audit_logs;
DROP TABLE IF EXISTS users;
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS customers;

SET FOREIGN_KEY_CHECKS = 1;

-- ------------------------------------------------------------------------------
-- 1. customers (Master Table — seeded with 25,000 rows in full dataset)
-- ------------------------------------------------------------------------------
CREATE TABLE customers (
    customer_id VARCHAR(15) NOT NULL,
    customer_name VARCHAR(100) NOT NULL,
    customer_age TINYINT UNSIGNED NOT NULL,
    gender VARCHAR(15) NOT NULL,
    customer_segment ENUM('Consumer', 'Premium', 'VIP', 'Business') NOT NULL,
    customer_city VARCHAR(60) NOT NULL,
    customer_state VARCHAR(60) NOT NULL,
    customer_country VARCHAR(60) NOT NULL,
    region VARCHAR(20) NOT NULL,
    customer_postal_code VARCHAR(15) NOT NULL,
    customer_acquisition_cost DECIMAL(10,2) NOT NULL,
    phone_encrypted VARBINARY(255) NULL COMMENT 'AES-256-CBC encrypted sensitive PII',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (customer_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ------------------------------------------------------------------------------
-- 2. products (Master Table — scaled to >= 3,000 rows in full dataset)
-- ------------------------------------------------------------------------------
CREATE TABLE products (
    product_id VARCHAR(15) NOT NULL,
    product_name VARCHAR(150) NOT NULL,
    product_category VARCHAR(50) NOT NULL,
    product_subcategory VARCHAR(50) NOT NULL,
    brand VARCHAR(60) NOT NULL,
    supplier VARCHAR(80) NOT NULL,
    unit_price DECIMAL(12,2) NOT NULL,
    product_cost DECIMAL(12,2) NOT NULL,
    stock INT UNSIGNED NOT NULL DEFAULT 100,
    product_rating DECIMAL(3,1) NULL DEFAULT 0.0,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (product_id),
    CONSTRAINT chk_products_stock CHECK (stock >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ------------------------------------------------------------------------------
-- 3. orders (Transaction Header Table — scaled to ~350,000 rows in full dataset)
-- ------------------------------------------------------------------------------
CREATE TABLE orders (
    order_id VARCHAR(20) NOT NULL,
    customer_id VARCHAR(15) NOT NULL,
    order_date DATE NOT NULL,
    order_time TIME NOT NULL,
    order_status ENUM('Completed', 'Pending', 'Cancelled', 'Returned') NOT NULL DEFAULT 'Pending',
    sales_channel ENUM('Mobile App', 'Website', 'Social Media', 'Marketplace') NOT NULL,
    payment_method VARCHAR(30) NOT NULL,
    payment_status VARCHAR(20) NOT NULL DEFAULT 'Paid',
    currency CHAR(3) NOT NULL DEFAULT 'USD',
    shipping_method VARCHAR(30) NOT NULL DEFAULT 'Standard',
    warehouse VARCHAR(15) NOT NULL,
    total_amount DECIMAL(14,2) NOT NULL DEFAULT 0.00,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (order_id),
    INDEX idx_orders_status_channel_date (order_status, sales_channel, order_date),
    INDEX idx_orders_customer (customer_id),
    CONSTRAINT fk_orders_customer
        FOREIGN KEY (customer_id) REFERENCES customers (customer_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ------------------------------------------------------------------------------
-- 4. order_items (Large Transaction Detail Table — >= 1,000,000 rows in full dataset)
--    Surrogate PK used because raw CSV contains duplicate (order_id, product_id) pairs.
-- ------------------------------------------------------------------------------
CREATE TABLE order_items (
    order_item_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    order_id VARCHAR(20) NOT NULL,
    product_id VARCHAR(15) NOT NULL,
    quantity INT UNSIGNED NOT NULL,
    unit_price DECIMAL(12,2) NOT NULL,
    discount_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    tax_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    shipping_cost DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    net_sales DECIMAL(14,2) NOT NULL,
    profit DECIMAL(14,2) NOT NULL,
    PRIMARY KEY (order_item_id),
    INDEX idx_order_items_order (order_id),
    INDEX idx_order_items_product (product_id),
    CONSTRAINT chk_order_items_quantity CHECK (quantity > 0),
    CONSTRAINT fk_order_items_order
        FOREIGN KEY (order_id) REFERENCES orders (order_id)
        ON UPDATE CASCADE
        ON DELETE CASCADE,
    CONSTRAINT fk_order_items_product
        FOREIGN KEY (product_id) REFERENCES products (product_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ------------------------------------------------------------------------------
-- 5. users (Application Auth Table)
-- ------------------------------------------------------------------------------
CREATE TABLE users (
    user_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
    username VARCHAR(50) NOT NULL,
    password_hash VARCHAR(255) NOT NULL COMMENT 'bcrypt hash',
    role ENUM('admin', 'operator', 'manager') NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id),
    UNIQUE KEY uq_users_username (username)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ------------------------------------------------------------------------------
-- 6. audit_logs (Security Audit Trail Table)
-- ------------------------------------------------------------------------------
CREATE TABLE audit_logs (
    log_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    table_name VARCHAR(50) NOT NULL,
    action_type ENUM('INSERT', 'UPDATE', 'DELETE') NOT NULL,
    record_id VARCHAR(50) NOT NULL,
    changed_by VARCHAR(100) NOT NULL,
    old_data JSON NULL,
    new_data JSON NULL,
    changed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (log_id),
    INDEX idx_audit_logs_table_time (table_name, changed_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ------------------------------------------------------------------------------
-- 7. personal_access_tokens (Laravel Sanctum API Bearer Token Store)
-- ------------------------------------------------------------------------------
CREATE TABLE personal_access_tokens (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    tokenable_type VARCHAR(255) NOT NULL,
    tokenable_id BIGINT UNSIGNED NOT NULL,
    name TEXT NOT NULL,
    token VARCHAR(64) NOT NULL,
    abilities TEXT NULL,
    last_used_at TIMESTAMP NULL,
    expires_at TIMESTAMP NULL,
    created_at TIMESTAMP NULL,
    updated_at TIMESTAMP NULL,
    PRIMARY KEY (id),
    UNIQUE KEY personal_access_tokens_token_unique (token),
    INDEX personal_access_tokens_tokenable_type_tokenable_id_index (tokenable_type, tokenable_id),
    INDEX personal_access_tokens_expires_at_index (expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
