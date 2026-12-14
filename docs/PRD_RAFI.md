# Product Requirements Document (PRD) — Cakupan: Infrastruktur, Skema Database, Backend API Laravel & Keamanan Database

## 1. Konteks Proyek & Batas Kepemilikan Direktori
- **Nama Proyek:** OmniStore OMS & Analytics Hub (Tugas Besar Sistem Basis Data - Kelompok 13)
- **Repositori:** `tubes-sbd-kelompok13-ecommerce`
- **Pemilik PRD Ini:** Rafi Mahendra (NIM: 108072500013)
- **Aturan Ketat Kepemilikan Folder (WAJIB DIPATUHI):**
  - **BOLEH DIBUAT / DIEDIT:** `docker-compose.yml`, `mysql/my.cnf`, `nginx/default.conf`, `.gitignore`, `.env.example`, `README.md`, `database/*`, dan `backend/*`.
  - **DILARANG DIUBAH (Sisakan Kosong untuk Rekan Tim):** `scripts/` (Kristian: generator 1 juta baris & cron backup), `frontend/` (Dzaky: Web UI), `jmeter/` (Dzaky: stress test Apache JMeter `.jmx`), dan `docs/` (Laporan akhir & diagram ERD).

## 2. Tech Stack & Lingkungan
- **DBMS:** MySQL 8.0 (Wajib menggunakan engine `InnoDB`).
- **Kontainerisasi:** Docker & Docker Compose (`docker-compose up -d --build`).
- **Backend Stack:** Laravel 11 (PHP 8.2-FPM + kontainer Nginx), driver MySQL PDO (dengan pengaturan connection pool terukur), hashing sandi `bcrypt`, dan autentikasi API berbasis token.
- **Target OS:** Linux (Fedora Workstation) & kompatibel lintas OS melalui Docker.

## 3. Konfigurasi MySQL 8 (`mysql/my.cnf` & CLI Flags Docker)
Aktifkan pengaturan berikut saat kontainer MySQL 8 berjalan:
- `default-storage-engine=INNODB`
- `log_bin=ON` dan `binlog_format=ROW` (wajib untuk Point-in-Time Recovery dengan `mysqlbinlog`)
- `slow_query_log=ON` dan `long_query_time=0.5` (wajib untuk pencatatan metrik bottleneck JMeter)
- `local_infile=1` (wajib untuk impor cepat `LOAD DATA INFILE` >= 1.000.000 baris)
- `max_connections=300`

## 4. Spesifikasi Skema Database (`database/schema.sql`)
Memperbaiki kelemahan normalisasi pada ERD Group Assignment #1 (menghapus duplikasi kolom demografi pelanggan dari tabel pesanan, menambahkan tabel master `products` dengan kolom `stock`, memperbaiki tipe data numerik, dan menegakkan kardinalitas `1 : 1..N` antara pesanan dan item). Buat **6 tabel**:

1. **`customers` (Tabel Master — 25.000 baris pada dataset penuh)**
   - `customer_id VARCHAR(15) PRIMARY KEY` (contoh: `CUST-000001`)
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
   - `phone_encrypted VARBINARY(255) NULL` (data sensitif PII terenkripsi AES-256)
   - `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`

2. **`products` (Tabel Master — diperluas menjadi >= 3.000 baris pada dataset penuh)**
   - `product_id VARCHAR(15) PRIMARY KEY` (contoh: `PROD-000001`)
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

3. **`orders` (Tabel Header Transaksi — diperluas menjadi ~350.000 baris pada dataset penuh)**
   - `order_id VARCHAR(20) PRIMARY KEY` (contoh: `ORD-301242`)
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
   - **Indeks:** Composite index `idx_orders_status_channel_date (order_status, sales_channel, order_date)` dan `idx_orders_customer (customer_id)`.

4. **`order_items` (Tabel Besar Detail Transaksi — diperluas menjadi >= 1.000.000 baris)**
   - `order_item_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY` (surrogate key karena CSV mentah memiliki beberapa pasangan `(order_id, product_id)` yang berulang dalam satu pesanan)
   - `order_id VARCHAR(20) NOT NULL` (FK -> `orders(order_id) ON DELETE CASCADE`)
   - `product_id VARCHAR(15) NOT NULL` (FK -> `products(product_id)`)
   - `quantity INT UNSIGNED NOT NULL CHECK (quantity > 0)`
   - `unit_price DECIMAL(12,2) NOT NULL`
   - `discount_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00`
   - `tax_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00`
   - `shipping_cost DECIMAL(12,2) NOT NULL DEFAULT 0.00`
   - `net_sales DECIMAL(14,2) NOT NULL`
   - `profit DECIMAL(14,2) NOT NULL`
   - **Indeks:** `idx_order_items_order (order_id)` dan `idx_order_items_product (product_id)`.

5. **`users` (Tabel Autentikasi Aplikasi)**
   - `user_id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY`
   - `username VARCHAR(50) NOT NULL UNIQUE`
   - `password_hash VARCHAR(255) NOT NULL` (hash bcrypt)
   - `role ENUM('admin', 'operator', 'manager') NOT NULL`
   - `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`

6. **`audit_logs` (Tabel Jejak Audit Keamanan)**
   - `log_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY`
   - `table_name VARCHAR(50) NOT NULL`
   - `action_type ENUM('INSERT', 'UPDATE', 'DELETE') NOT NULL`
   - `record_id VARCHAR(50) NOT NULL`
   - `changed_by VARCHAR(100) NOT NULL`
   - `old_data JSON NULL`
   - `new_data JSON NULL`
   - `changed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`

## 5. File Sampel Awal (`database/seed_sample.sql`)
Menyediakan data sampel ringan (~50 pelanggan, ~30 produk, ~100 pesanan, ~250 item pesanan, serta 3 akun default: `admin1`, `operator1`, `manager1` dengan sandi ter-hash bcrypt) agar backend Laravel dan fitur keamanan dapat langsung diuji sebelum generator 1.000.000 baris dijalankan.

## 6. Kebutuhan Keamanan Database (`database/security.sql` — Rubrik Tahap 6)
1. **RBAC (3 Role + >= 10 Pengaturan Hak Akses):**
   - Buat role: `role_admin`, `role_operator`, `role_manager`.
   - Buat akun user MySQL: `user_admin`, `user_operator`, `user_manager` dan kaitkan ke role masing-masing (`SET DEFAULT ROLE ALL`).
   - Sertakan **minimal 10 pernyataan `GRANT` eksplisit** (di luar ownership), mencakup:
     - **Hak akses tingkat kolom:** `GRANT SELECT (product_id, product_name, product_category, brand, unit_price, stock, product_rating) ON omnistore_db.products TO 'role_operator';` (menyembunyikan modal `product_cost`).
     - **Delegasi hak akses:** `GRANT SELECT, INSERT, UPDATE, DELETE ON omnistore_db.* TO 'role_admin' WITH GRANT OPTION;`
     - Pembagian hak `SELECT`, `INSERT`, `UPDATE` secara granular pada tabel `orders`, `order_items`, `customers`, `audit_logs`, dan View untuk ketiga role.
2. **Akun Aplikasi Berprinsip Least Privilege:**
   - Buat akun khusus aplikasi Laravel `'omnistore_app'@'%'` yang HANYA memiliki hak `SELECT, INSERT, UPDATE, DELETE` pada `omnistore_db.*` (TANPA `DROP`, TANPA `ALTER`, TANPA `GRANT OPTION`, dan DILARANG memakai `root` di `.env` Laravel).
3. **Database Views:**
   - `v_customers_public`: Menampilkan kolom `customers` TANPA `phone_encrypted` dan `customer_acquisition_cost`.
   - `v_channel_sales_summary`: Ringkasan jumlah pesanan, total penjualan bersih, dan profit yang dikelompokkan berdasarkan `sales_channel` dan `order_status`.
4. **Audit Triggers:**
   - `trg_products_after_update`: Mencatat perubahan `unit_price` dan `stock` (`OLD` vs `NEW` dalam format `JSON_OBJECT`) ke tabel `audit_logs`.
   - `trg_orders_after_delete`: Mencatat data pesanan yang dihapus ke tabel `audit_logs`.
5. **Skrip Uji Dua Arah & Pencabutan Hak (`database/test_security.sql`):**
   - Berisi perintah SQL siap pakai yang membuktikan query yang diizinkan berhasil, query yang dilarang ditolak MySQL, serta satu skenario demonstrasi `REVOKE`.

## 7. Spesifikasi Backend API Laravel (`backend/` — Rubrik Tahap 3 & 6)
- Struktur kode Laravel dibuat sederhana, bersih, dan mudah dipahami (Controller + Middleware standar tanpa abstraksi berlebihan).
- Konfigurasi worker PHP-FPM (`pm.max_children`) dan koneksi MySQL ditulis eksplisit agar mudah dicatat pada laporan lingkungan JMeter.
- **Endpoint Wajib:**
  1. `POST /api/auth/login` — Memverifikasi hash sandi `bcrypt` menggunakan `Hash::check()`, menerbitkan API bearer token, serta mengembalikan `user_id`, `username`, dan `role`.
  2. `GET /api/products`, `POST /api/products`, `PUT /api/products/{id}`, `DELETE /api/products/{id}` — CRUD lengkap dengan pembatasan role (`admin` akses penuh, `operator` hanya baca tanpa kolom `product_cost`).
  3. `GET /api/customers`, `POST /api/customers`, `PUT /api/customers/{id}`, `DELETE /api/customers/{id}` — CRUD lengkap dengan enkripsi/dekripsi `phone` memakai `openssl_encrypt` / `openssl_decrypt` (`AES-256-CBC`) menggunakan `AES_SECRET_KEY` dari `.env` (tidak ditulis langsung di kode).
  4. `GET /api/orders` — Pencarian dan filter berpaginasi pada dataset 1 juta+ baris (`?page=1&limit=20&status=Completed&channel=Mobile App&search=ORD-`). Batasi `limit <= 100` dengan paginasi Query Builder Laravel (`paginate()`).
  5. `POST /api/orders/checkout` — **Transaksi Multi-Tabel InnoDB**:
     - Menerima `{ customer_id, sales_channel, payment_method, warehouse, items: [{ product_id, quantity }] }`.
     - Menjalankan `DB::beginTransaction()` -> `Product::where('product_id', $id)->lockForUpdate()->first()` (`SELECT ... FOR UPDATE`) -> validasi `stock >= quantity` -> kurangi `stock` -> simpan ke `orders` dan `order_items` -> `DB::commit()` (atau `DB::rollBack()` dengan status HTTP 400 jika stok tidak mencukupi).
  6. `GET /api/reports/summary` — Query agregasi yang mengembalikan: (a) Omzet & profit per bulan, (b) Top 10 produk terlaris, dan (c) Rincian penjualan per `sales_channel`.
  7. `GET /api/security/audit-logs` — Menampilkan riwayat terbaru dari `audit_logs` (khusus role `admin`).
  8. **Endpoint Perbandingan SQL Injection (Khusus Demo Lokal):**
     - `GET /api/demo/sqli-vulnerable?q=...` — Sengaja menggunakan penggabungan string mentah (`DB::select("SELECT product_id, product_name, unit_price, stock FROM products WHERE product_name LIKE '%" . $q . "%'")`) untuk membuktikan payload `' OR '1'='1` berhasil membobol filter.
     - `GET /api/demo/sqli-secure?q=...` — Menggunakan prepared statement berparameter (`DB::select("SELECT product_id, product_name, unit_price, stock FROM products WHERE product_name LIKE ?", ['%' . $q . '%'])`) + validasi input untuk membuktikan payload yang sama aman dan mengembalikan 0 baris.

## 8. Dokumentasi (`README.md`)
- Wajib memuat langkah instalasi (`cp .env.example .env`, `docker-compose up -d --build`), kredensial akun default, dan **Kontrak REST API** lengkap (URL, metode HTTP, header, serta contoh JSON request/response) agar Dzaky dapat mengerjakan `frontend/` dan `jmeter/rencana.jmx` secara mandiri.

