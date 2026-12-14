# OmniStore OMS & Analytics Hub

**Tugas Besar Sistem Basis Data — Kelompok 13**

Repository ini berisi infrastruktur Docker, skema database relasional ternormalisasi (MySQL 8.0 InnoDB), konfigurasi keamanan database (RBAC, Views, Audit Triggers, Least-Privilege), serta REST API Backend berbasis **Laravel 13 (PHP 8.4-FPM + Nginx)** untuk sistem Order Management System (OMS) & Analytics Hub berskala 1.000.000+ baris transaksi.

---

## 1. Arsitektur & Spesifikasi Lingkungan (JMeter Reference)

| Komponen | Teknologi / Konfigurasi | Port |
| :--- | :--- | :--- |
| **DBMS** | MySQL 8.0 (`InnoDB` only, `max_connections=300`, `binlog_format=ROW`, `slow_query_log=ON`, `long_query_time=0.5`, `local_infile=1`) | `3306` |
| **Backend API** | Laravel 13 + PHP 8.4-FPM (`pm=dynamic`, `pm.max_children=50`, `pm.start_servers=10`, `pm.min_spare_servers=5`, `pm.max_spare_servers=20`, `pm.max_requests=500`) | `9000` (internal) |
| **Web Server / Gateway** | Nginx (`nginx:alpine`, FastCGI ke `backend:9000`) | `8000` |
| **DB Admin UI** | phpMyAdmin (`phpmyadmin:latest`) | `8081` |

---

## 2. Quick Start (Linux & Windows via Docker)

1. **Clone repository & siapkan `.env`:**
   ```bash
   git clone <repo-url>
   cd tubes-sbd-kelompok13-ecommerce
   cp .env.example .env
   ```
   *(Opsional: sesuaikan `MYSQL_ROOT_PASSWORD`, `MYSQL_PASSWORD`, `DB_PASSWORD`, dan `AES_SECRET_KEY` di `.env`.)*

2. **Jalankan seluruh stack dengan Docker Compose:**
   ```bash
   docker compose up -d --build
   ```
   Pada startup pertama, MySQL otomatis menjalankan:
   - `01-schema.sql` — 6 tabel inti InnoDB + `personal_access_tokens`
   - `02-seed_sample.sql` — 50 customers, 30 products, 100 orders, 250 order_items, 3 user default
   - `03-security.sql` — 2 views, 2 audit triggers, 3 roles + 3 MySQL users (14 privilege grants), akun least-privilege `omnistore_app`

3. **Akses layanan:**
   - **API Health Check:** `http://localhost:8000/api/health`
   - **phpMyAdmin:** `http://localhost:8081`

4. **Reset database bersih (jika mengubah file di `database/`):**
   ```bash
   docker compose down -v
   docker compose up -d --build
   ```

> **Catatan Dataset 1 Juta Baris:** Folder `raw_dataset/` tidak di-commit ke Git (diabaikan oleh `.gitignore`). Untuk menjalankan script generator 1.000.000+ baris milik Kristian di `scripts/`, letakkan CSV mentah ke folder `raw_dataset/` lokal terlebih dahulu.

---

## 3. Kredensial Default

### A. Akun Aplikasi (Tabel `users` — Password Hash `bcrypt`)
Digunakan untuk login melalui `POST /api/auth/login`:

| Username | Password | Role | Hak Akses API |
| :--- | :--- | :--- | :--- |
| `admin1` | `Admin@123` | `admin` | Full CRUD Products & Customers (dekripsi `phone`), Orders, Checkout, Reports, Audit Logs |
| `operator1` | `Operator@123` | `operator` | Read-only Products (tanpa `product_cost`), Read-only Customers (tanpa `phone` & `CAC`), Orders & Checkout |
| `manager1` | `Manager@123` | `manager` | Read-only Products (termasuk `product_cost`), Read-only Customers (masked), Orders, Reports Summary |

### B. Akun MySQL RBAC (Untuk Pengujian Keamanan & phpMyAdmin)
| MySQL User | Password | Role / Hak Akses |
| :--- | :--- | :--- |
| `root` | Sesuai `MYSQL_ROOT_PASSWORD` di `.env` | Superuser (hanya untuk administrasi, **TIDAK dipakai Laravel**) |
| `omnistore_app` | Sesuai `MYSQL_PASSWORD` di `.env` | Least-privilege app account (`SELECT, INSERT, UPDATE, DELETE` saja pada `omnistore_db.*`) |
| `user_admin` | `AdminDb@123` | `role_admin` (Full DML `WITH GRANT OPTION`, View & Trigger) |
| `user_operator` | `OperatorDb@123` | `role_operator` (Column-level `SELECT` products tanpa `product_cost`, `UPDATE(stock)`, DML orders tanpa `DELETE`, view `v_customers_public`) |
| `user_manager` | `ManagerDb@123` | `role_manager` (Read-only products, orders, order_items, `v_customers_public`, `v_channel_sales_summary`, `audit_logs`) |

Script pengujian dua arah (allowed vs forbidden + demo `REVOKE`) tersedia di [`database/test_security.sql`](database/test_security.sql).

---

## 4. REST API Contract (Base URL: `http://localhost:8000/api`)

Semua request & response menggunakan JSON:
```http
Accept: application/json
Content-Type: application/json
```
Endpoint terproteksi wajib menyertakan header:
```http
Authorization: Bearer <token>
```

---

### 4.1 Authentication

#### `POST /api/auth/login` *(Public)*
**Request Body:**
```json
{
  "username": "admin1",
  "password": "Admin@123"
}
```
**Response `200 OK`:**
```json
{
  "message": "Login successful",
  "token": "1|xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
  "token_type": "Bearer",
  "user": {
    "user_id": 1,
    "username": "admin1",
    "role": "admin"
  }
}
```
**Error `401 Unauthorized`:** `{ "message": "Invalid username or password" }`

#### `GET /api/auth/me` *(Auth)*
Mengembalikan `{ "user_id", "username", "role" }` user aktif.

#### `POST /api/auth/logout` *(Auth)*
Mencabut Bearer token aktif saat ini.

---

### 4.2 Products CRUD

#### `GET /api/products` *(Auth: `admin`, `operator`, `manager`)*
**Query Params:** `?page=1&limit=20&search=Apple&category=Electronics` (`limit` maks `100`).
- Untuk role `operator`, field `product_cost` **otomatis disembunyikan**.

**Response `200 OK` (Laravel Paginator):**
```json
{
  "current_page": 1,
  "data": [
    {
      "product_id": "PROD-000001",
      "product_name": "Apple Sharable bifurcated algorithm Smartphones",
      "product_category": "Electronics",
      "product_subcategory": "Smartphones",
      "brand": "Apple",
      "supplier": "Alibaba",
      "unit_price": 686.9,
      "product_cost": 474.06,
      "stock": 142,
      "product_rating": 4.3,
      "created_at": "2026-12-14T08:00:00.000000Z"
    }
  ],
  "per_page": 20,
  "total": 30
}
```

#### `GET /api/products/{id}` *(Auth)*
Mengembalikan detail 1 produk (`product_cost` disembunyikan untuk `operator`).

#### `POST /api/products` *(Auth: `admin` only)*
**Request Body:**
```json
{
  "product_id": "PROD-999001",
  "product_name": "OmniStore Mechanical Keyboard",
  "product_category": "Electronics",
  "product_subcategory": "Accessories",
  "brand": "Keychron",
  "supplier": "Global Tech",
  "unit_price": 129.99,
  "product_cost": 72.50,
  "stock": 50,
  "product_rating": 4.8
}
```
**Response `201 Created`:** `{ "message": "Product created", "data": { ... } }`

#### `PUT /api/products/{id}` *(Auth: `admin` only)*
Update sebagian atau seluruh field produk. Perubahan `unit_price` atau `stock` otomatis dicatat oleh trigger `trg_products_after_update` ke `audit_logs`.

#### `DELETE /api/products/{id}` *(Auth: `admin` only)*
**Response `200 OK`:** `{ "message": "Product deleted" }`

---

### 4.3 Customers CRUD (AES-256-CBC Phone Encryption)

#### `GET /api/customers` *(Auth)*
**Query Params:** `?page=1&limit=20&search=Donna&segment=VIP`
- Role `admin`: field `phone` dikembalikan hasil dekripsi AES-256-CBC dari `phone_encrypted`.
- Role `operator`/`manager`: `customer_acquisition_cost` disembunyikan dan `phone` disamarkan (`***ENCRYPTED***`).

#### `POST /api/customers` *(Auth: `admin` only)*
**Request Body:**
```json
{
  "customer_id": "CUST-999001",
  "customer_name": "Budi Santoso",
  "customer_age": 28,
  "gender": "Male",
  "customer_segment": "VIP",
  "customer_city": "Bandung",
  "customer_state": "West Java",
  "customer_country": "Indonesia",
  "region": "South",
  "customer_postal_code": "40132",
  "customer_acquisition_cost": 18.50,
  "phone": "+6281234567890"
}
```
**Response `201 Created`:** `phone` disimpan terenkripsi (`VARBINARY(255)`) di `phone_encrypted`, dan dikembalikan dalam format terdekripsi pada response JSON.

#### `PUT /api/customers/{id}` & `DELETE /api/customers/{id}` *(Auth: `admin` only)*

---

### 4.4 Orders & Transactional Checkout (InnoDB `SELECT ... FOR UPDATE`)

#### `GET /api/orders` *(Auth)*
**Query Params:** `?page=1&limit=20&status=Completed&channel=Mobile App&search=ORD-` (`limit` maks `100`).
Memanfaatkan composite index `idx_orders_status_channel_date (order_status, sales_channel, order_date)`.

#### `GET /api/orders/{id}` *(Auth)*
Mengembalikan header order beserta relasi `items`.

#### `POST /api/orders/checkout` *(Auth: `admin`, `operator`)*
Menjalankan transaksi multi-tabel InnoDB (`DB::beginTransaction()` → `lockForUpdate()` → cek stok → kurangi stok → insert `orders` & `order_items` → `DB::commit()` / `DB::rollBack()`).

**Request Body:**
```json
{
  "customer_id": "CUST-000001",
  "sales_channel": "Mobile App",
  "payment_method": "Digital Wallet",
  "warehouse": "WH-003",
  "shipping_method": "Express",
  "currency": "USD",
  "items": [
    { "product_id": "PROD-000001", "quantity": 2 },
    { "product_id": "PROD-000035", "quantity": 1 }
  ]
}
```
**Response `201 Created`:**
```json
{
  "message": "Checkout completed successfully",
  "order": {
    "order_id": "ORD-A1B2C3D4E5",
    "customer_id": "CUST-000001",
    "order_status": "Completed",
    "total_amount": 1842.65,
    "items": [ ... ]
  }
}
```
**Error `400 Bad Request` (Stok Tidak Cukup — Otomatis Rollback):**
```json
{
  "message": "Insufficient stock",
  "product_id": "PROD-000001",
  "available_stock": 5,
  "requested_quantity": 999
}
```

---

### 4.5 Analytics Reports

#### `GET /api/reports/summary` *(Auth: `admin`, `manager`)*
**Response `200 OK`:**
```json
{
  "monthly_sales": [
    { "month": "2024-01", "total_orders": 5, "total_revenue": 12450.20, "total_profit": 4120.50 }
  ],
  "top_products": [
    { "product_id": "PROD-000001", "product_name": "...", "product_category": "Electronics", "brand": "Apple", "total_units_sold": 32, "total_revenue": 21980.80, "total_profit": 6810.40 }
  ],
  "channel_breakdown": [
    { "sales_channel": "Mobile App", "total_orders": 28, "total_units_sold": 74, "total_revenue": 54210.45, "total_profit": 18230.10 }
  ]
}
```

---

### 4.6 Security Audit Logs

#### `GET /api/security/audit-logs` *(Auth: `admin` only)*
**Query Params:** `?page=1&limit=50` (`limit` maks `100`).
Mengembalikan daftar perubahan yang direkam oleh trigger `trg_products_after_update` dan `trg_orders_after_delete`.

---

### 4.7 Demo SQL Injection (Local Demo Only)

#### `GET /api/demo/sqli-vulnerable?q=' OR '1'='1` *(Public)*
Menggunakan raw string concatenation untuk membuktikan payload `' OR '1'='1` membocorkan seluruh isi tabel `products`.

#### `GET /api/demo/sqli-secure?q=' OR '1'='1` *(Public)*
Menggunakan parameterized prepared statement (`?`) + validasi input, sehingga payload yang sama aman dan mengembalikan `count: 0`.
