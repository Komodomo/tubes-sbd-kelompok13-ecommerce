# Product Requirements Document (PRD) — Scope: Infrastructure, Database Schema, Laravel Backend API & Database Security

## 1. Project Context & Scope Boundaries
- **Project Name:** OmniStore OMS & Analytics Hub (Tugas Besar Sistem Basis Data - Kelompok 13)
- **Repository:** `tubes-sbd-kelompok13-ecommerce`
- **Owner of This PRD:** Rafi Mahendra (NIM: 108072500013)
- **Strict Directory Ownership (CRITICAL RULE):**
  - **ALLOWED TO CREATE/EDIT:** `docker-compose.yml`, `mysql/my.cnf`, `nginx/default.conf`, `.gitignore`, `.env.example`, `README.md`, `database/*`, and `backend/*`.
  - **DO NOT TOUCH / LEAVE EMPTY FOR TEAMMATES:** `scripts/` (Kristian: 1M-row generator & backup cron), `frontend/` (Dzaky: Web UI), `jmeter/` (Dzaky: Apache JMeter `.jmx` stress test), and `docs/` (Final report & ERD diagrams).

## 2. Tech Stack & Environment
- **DBMS:** MySQL 8.0 (Engine: `InnoDB` ONLY).
- **Containerization:** Docker & Docker Compose (`docker-compose up -d --build`).
- **Backend Stack:** Laravel 11 (PHP 8.2-FPM + Nginx container), MySQL PDO driver (with configurable connection/pool settings), `bcrypt` password hashing, and token-based API authentication.
- **Target OS:** Linux (Fedora Workstation) & Windows compatibility via Docker.

## 3. MySQL 8 Configuration (`mysql/my.cnf`)
Configure the MySQL 8 container at startup with:
- `default-storage-engine=INNODB`
- `log_bin=ON` and `binlog_format=ROW` (required for Point-in-Time Recovery with `mysqlbinlog`)
- `slow_query_log=ON` and `long_query_time=0.5` (required for JMeter bottleneck metrics)
- `local_infile=1` (required for fast `LOAD DATA INFILE` of 1,000,000+ rows)
- `max_connections=300`

## 4. Database Schema Specification (`database/schema.sql`)
Fix the normalization flaws from Group Assignment #1 (remove duplicated customer demographic columns from orders, add `products` master table with `stock`, fix numeric types, and enforce `1 : 1..N` order-to-items cardinality). Create **6 tables**:

1. **`customers` (Master Table — seeded with 25,000 rows in full dataset)**
   - `customer_id VARCHAR(15) PRIMARY KEY` (e.g., `CUST-000001`)
   - `customer_name VARCHAR(100) NOT NULL`
   - `customer_age TINYINT UNSIGNED NOT NULL`
   - `gender VARCHAR(15) NOT NULL`
   - `customer_segment ENUM('Consumer', 'Premium', 'VIP', 'Business') NOT NULL`
   - `customer_city VARCHAR(60) NOT NULL`
   - `customer_state VARCHAR(60) NOT NULL`
   - `customer_country VARCHAR(60) NOT NULL`
   - `region VARCHAR(20) NOT NULL`
   - `customer_postal_code VARCHAR(15) NOT NULL`
   - `customer_acquisition_cost DECIMAL(10,2) NOT NULL`
   - `phone_encrypted VARBINARY(255) NULL` (encrypted sensitive PII using AES-256)
   - `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`

2. **`products` (Master Table — scaled to >= 3,000 rows in full dataset)**
   - `product_id VARCHAR(15) PRIMARY KEY` (e.g., `PROD-000001`)
   - `product_name VARCHAR(150) NOT NULL`
   - `product_category VARCHAR(50) NOT NULL`
   - `product_subcategory VARCHAR(50) NOT NULL`
   - `brand VARCHAR(60) NOT NULL`
   - `supplier VARCHAR(80) NOT NULL`
   - `unit_price DECIMAL(12,2) NOT NULL`
   - `product_cost DECIMAL(12,2) NOT NULL`
   - `stock INT UNSIGNED NOT NULL DEFAULT 100 CHECK (stock >= 0)`
   - `product_rating DECIMAL(3,1) DEFAULT 0.0`
   - `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`

3. **`orders` (Transaction Header Table — scaled to ~350,000 rows in full dataset)**
   - `order_id VARCHAR(20) PRIMARY KEY` (e.g., `ORD-301242`)
   - `customer_id VARCHAR(15) NOT NULL` (FK -> `customers(customer_id)`)
   - `order_date DATE NOT NULL`
   - `order_time TIME NOT NULL`
   - `order_status ENUM('Completed', 'Pending', 'Cancelled', 'Returned') NOT NULL DEFAULT 'Pending'`
   - `sales_channel ENUM('Mobile App', 'Website', 'Social Media', 'Marketplace') NOT NULL`
   - `payment_method VARCHAR(30) NOT NULL`
   - `payment_status VARCHAR(20) NOT NULL DEFAULT 'Paid'`
   - `currency CHAR(3) NOT NULL DEFAULT 'USD'`
   - `shipping_method VARCHAR(30) NOT NULL DEFAULT 'Standard'`
   - `warehouse VARCHAR(15) NOT NULL`
   - `total_amount DECIMAL(14,2) NOT NULL DEFAULT 0.00`
   - `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`
   - **Indexes:** Composite index `idx_orders_status_channel_date (order_status, sales_channel, order_date)` and `idx_orders_customer (customer_id)`.

4. **`order_items` (Large Transaction Detail Table — scaled to >= 1,000,000 rows in full dataset)**
   - `order_item_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY` (surrogate key because raw CSV has duplicate `(order_id, product_id)` pairs)
   - `order_id VARCHAR(20) NOT NULL` (FK -> `orders(order_id) ON DELETE CASCADE`)
   - `product_id VARCHAR(15) NOT NULL` (FK -> `products(product_id)`)
   - `quantity INT UNSIGNED NOT NULL CHECK (quantity > 0)`
   - `unit_price DECIMAL(12,2) NOT NULL`
   - `discount_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00`
   - `tax_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00`
   - `shipping_cost DECIMAL(12,2) NOT NULL DEFAULT 0.00`
   - `net_sales DECIMAL(14,2) NOT NULL`
   - `profit DECIMAL(14,2) NOT NULL`
   - **Indexes:** `idx_order_items_order (order_id)` and `idx_order_items_product (product_id)`.

5. **`users` (Application Auth Table)**
   - `user_id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY`
   - `username VARCHAR(50) NOT NULL UNIQUE`
   - `password_hash VARCHAR(255) NOT NULL` (bcrypt hash)
   - `role ENUM('admin', 'operator', 'manager') NOT NULL`
   - `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`

6. **`audit_logs` (Security Audit Trail Table)**
   - `log_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY`
   - `table_name VARCHAR(50) NOT NULL`
   - `action_type ENUM('INSERT', 'UPDATE', 'DELETE') NOT NULL`
   - `record_id VARCHAR(50) NOT NULL`
   - `changed_by VARCHAR(100) NOT NULL`
   - `old_data JSON NULL`
   - `new_data JSON NULL`
   - `changed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`

## 5. Sample Seed File (`database/seed_sample.sql`)
Provide a lightweight SQL seed (~50 customers, ~30 products, ~100 orders, ~250 order_items, and 3 default users: `admin1`, `operator1`, `manager1` with bcrypt-hashed passwords) so the Laravel backend and security features can be verified immediately before the 1,000,000-row generator runs.

## 6. Database Security Requirements (`database/security.sql` — Rubric Stage 6)
1. **RBAC (3 Roles + >= 10 Privilege Grants):**
   - Create roles: `role_admin`, `role_operator`, `role_manager`.
   - Create MySQL users: `user_admin`, `user_operator`, `user_manager` and assign respective roles (`SET DEFAULT ROLE ALL`).
   - Include **at least 10 explicit `GRANT` statements** (excluding ownership), including:
     - **Column-level privilege:** `GRANT SELECT (product_id, product_name, product_category, brand, unit_price, stock, product_rating) ON omnistore_db.products TO 'role_operator';` (hiding `product_cost`).
     - **Grant delegation:** `GRANT SELECT, INSERT, UPDATE, DELETE ON omnistore_db.* TO 'role_admin' WITH GRANT OPTION;`
     - Granular `SELECT`, `INSERT`, `UPDATE` permissions on `orders`, `order_items`, `customers`, `audit_logs`, and views across the 3 roles.
2. **Least Privilege Application Account:**
   - Create dedicated Laravel app account `'omnistore_app'@'%'` with ONLY `SELECT, INSERT, UPDATE, DELETE` on `omnistore_db.*` (NO `DROP`, NO `ALTER`, NO `GRANT OPTION`, NEVER use `root` in Laravel `.env`).
3. **Database Views:**
   - `v_customers_public`: Exposes `customers` columns WITHOUT `phone_encrypted` and `customer_acquisition_cost`.
   - `v_channel_sales_summary`: Aggregated order count, net sales, and profit grouped by `sales_channel` and `order_status`.
4. **Audit Triggers:**
   - `trg_products_after_update`: Logs `unit_price` and `stock` changes (`OLD` vs `NEW` as `JSON_OBJECT`) into `audit_logs`.
   - `trg_orders_after_delete`: Logs deleted order records into `audit_logs`.
5. **Two-Way Verification & Revoke Test Script (`database/test_security.sql`):**
   - Ready-to-run SQL commands demonstrating allowed queries succeeding, forbidden queries failing (e.g., `user_operator` selecting `product_cost` or deleting from `orders`), and one `REVOKE` demonstration.

## 7. Laravel Backend API Specification (`backend/` — Rubric Stage 3 & 6)
- Keep Laravel code clean, straightforward, and easy to read (simple Controllers + Middleware, avoiding unnecessary over-abstraction).
- Configure PHP-FPM worker settings (`pm.max_children`) and MySQL connection parameters explicitly so they can be documented in the JMeter environment section.
- **Endpoints Required:**
  1. `POST /api/auth/login` — Verifies `bcrypt` password hash using `Hash::check()`, issues API bearer token, and returns `user_id`, `username`, and `role`.
  2. `GET /api/products`, `POST /api/products`, `PUT /api/products/{id}`, `DELETE /api/products/{id}` — Full CRUD with role authorization (`admin` full access, `operator` read-only without `product_cost`).
  3. `GET /api/customers`, `POST /api/customers`, `PUT /api/customers/{id}`, `DELETE /api/customers/{id}` — Full CRUD encrypting/decrypting `phone` using `openssl_encrypt` / `openssl_decrypt` (`AES-256-CBC`) with `AES_SECRET_KEY` loaded from `.env` (never hardcoded).
  4. `GET /api/orders` — Paginated search & filter on the 1M+ row dataset (`?page=1&limit=20&status=Completed&channel=Mobile App&search=ORD-`). Enforce `limit <= 100` using Laravel Query Builder pagination (`paginate()`).
  5. `POST /api/orders/checkout` — **Multi-table InnoDB Transaction**:
     - Accepts `{ customer_id, sales_channel, payment_method, warehouse, items: [{ product_id, quantity }] }`.
     - Executes `DB::beginTransaction()` -> `Product::where('product_id', $id)->lockForUpdate()->first()` (`SELECT ... FOR UPDATE`) -> validates `stock >= quantity` -> decrements `stock` -> inserts into `orders` and `order_items` -> `DB::commit()` (or `DB::rollBack()` with HTTP 400 if stock is insufficient).
  6. `GET /api/reports/summary` — Aggregation query returning: (a) Monthly revenue & profit, (b) Top 10 best-selling products, (c) Sales breakdown by `sales_channel`.
  7. `GET /api/security/audit-logs` — Returns recent rows from `audit_logs` (`admin` role only).
  8. **SQL Injection Comparison Endpoints (Local Demo Only):**
     - `GET /api/demo/sqli-vulnerable?q=...` — Intentionally uses raw string concatenation (`DB::select("SELECT product_id, product_name, unit_price, stock FROM products WHERE product_name LIKE '%" . $q . "%'")`) to prove `' OR '1'='1` bypasses filtering.
     - `GET /api/demo/sqli-secure?q=...` — Uses parameterized prepared statement (`DB::select("SELECT product_id, product_name, unit_price, stock FROM products WHERE product_name LIKE ?", ['%' . $q . '%'])`) + input validation to prove the same payload returns 0 rows safely.

## 8. Documentation (`README.md`)
- Must include exact setup steps (`cp .env.example .env`, `docker-compose up -d --build`), default login credentials, and a complete **REST API Contract** (URLs, HTTP methods, headers, request/response JSON payloads) so Dzaky can build `frontend/` and `jmeter/rencana.jmx` independently.
