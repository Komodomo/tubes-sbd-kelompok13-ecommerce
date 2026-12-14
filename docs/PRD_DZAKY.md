# Product Requirements Document (PRD) — Cakupan: Antarmuka Frontend Web, Stress Test Apache JMeter & Perakitan Akhir

## 1. Konteks Proyek & Batas Kepemilikan Direktori
- **Nama Proyek:** OmniStore OMS & Analytics Hub (Tugas Besar Sistem Basis Data - Kelompok 13)
- **Repositori:** `tubes-sbd-kelompok13-ecommerce`
- **Pemilik PRD Ini:** Muhammad Dzaky (NIM: 108072500068)
- **Aturan Ketat Kepemilikan Folder (WAJIB DIPATUHI):**
  - **BOLEH DIBUAT / DIEDIT:** `frontend/*`, `jmeter/*`, `docs/architecture.png`, serta berkas perakitan laporan/slide akhir di `docs/*`.
  - **DILARANG DIUBAH (Milik Anggota Lain):** `docker-compose.yml`, `mysql/*`, `nginx/*`, `database/*`, `backend/*` (Rafi), dan `scripts/*` (Kristian).
- **Target Tahap Rubrik:** Tahap 3 (Frontend Web & Diagram Arsitektur), Tahap 4 (Load & Stress Test dengan Apache JMeter), dan Tahap 7 (Laporan PDF Akhir, Slide Presentasi & Video Demo <= 10 Menit).

## 2. Kontrak REST API Backend (Disediakan oleh Rafi di `backend/`)
Base URL: `http://localhost:8000/api` (melalui Nginx/Docker; periksa `README.md` untuk nomor port pasti). Semua endpoint terproteksi wajib menyertakan header `Authorization: Bearer <token>`.

1. **Autentikasi Login:**
   - `POST /api/auth/login`
   - Body: `{ "username": "admin1", "password": "Admin@123" }` (tersedia juga `operator1` / `Operator@123` dan `manager1` / `Manager@123`).
   - Response: `{ "token": "...", "user": { "user_id": 1, "username": "admin1", "role": "admin" } }`.
2. **CRUD Produk (Tabel Master 1):**
   - `GET /api/products?page=1&limit=20&search=...` (Catatan: kolom `product_cost` disembunyikan otomatis jika login sebagai `operator`).
   - `POST /api/products`, `PUT /api/products/{id}`, `DELETE /api/products/{id}` (khusus role `admin`).
3. **CRUD Pelanggan (Tabel Master 2 — PII Terenkripsi):**
   - `GET /api/customers?page=1&limit=20&search=...` (menampilkan kolom `phone` hasil dekripsi AES untuk role yang berhak).
   - `POST /api/customers`, `PUT /api/customers/{id}`, `DELETE /api/customers/{id}`.
4. **Pencarian & Filter Berpaginasi pada Dataset 1 Juta+ Baris:**
   - `GET /api/orders?page=1&limit=20&status=Completed&channel=Mobile App&search=ORD-`
   - Tidak boleh menarik seluruh 1.000.000 baris sekaligus; gunakan navigasi halaman (`current_page`, `last_page`, `total`, `data`).
5. **Transaksi Multi-Tabel Checkout:**
   - `POST /api/orders/checkout`
   - Body: `{ "customer_id": "CUST-000001", "sales_channel": "Website", "payment_method": "Digital Wallet", "warehouse": "WH-001", "items": [{ "product_id": "PROD-000001", "quantity": 2 }] }`
   - Menjalankan kunci baris InnoDB `SELECT ... FOR UPDATE`, mengurangi `products.stock`, dan menyimpan ke `orders` serta `order_items`. Mengembalikan HTTP 400 jika stok tidak mencukupi.
6. **Laporan & Agregasi Analitik:**
   - `GET /api/reports/summary` -> mengembalikan omzet & profit per bulan, Top 10 produk terlaris, dan rincian penjualan per `sales_channel`.
7. **Log Audit Keamanan & Demo SQL Injection:**
   - `GET /api/security/audit-logs` (khusus `admin`).
   - `GET /api/demo/sqli-vulnerable?q=...` dibanding `GET /api/demo/sqli-secure?q=...`.

## 3. Target Tahap 3: Antarmuka Web Frontend (`frontend/`) & Diagram Arsitektur
1. **Aplikasi Web Responsif (`frontend/`):**
   - Dapat dibuat menggunakan HTML5 + Tailwind CSS + Vanilla JS (atau Next.js/React) yang terhubung ke API Laravel.
   - Wajib memiliki 5 tampilan fungsional berikut:
     1. **Halaman Login:** Mendukung login multi-role (`admin`, `operator`, `manager`), menampilkan identitas user/role aktif, dan tombol logout.
     2. **Manajemen Produk & Pelanggan:** Form/modal CRUD untuk `products` dan `customers` (memperlihatkan input/tampilan nomor telepon terenkripsi AES dan tersembunyinya `product_cost` pada akun `operator`).
     3. **Eksplorasi Pesanan (1 Juta+ Baris):** Kolom pencarian (`order_id`), filter dropdown (`order_status`, `sales_channel`), dan tombol paginasi Next/Previous.
     4. **Form Transaksi Checkout Baru:** Pilih pelanggan, kanal penjualan, metode pembayaran, dan tambah beberapa item produk beserta jumlahnya; menampilkan pesan validasi jika stok kurang.
     5. **Halaman Laporan & Demo Keamanan:** Kartu/grafik ringkasan dari `/api/reports/summary`, tabel riwayat dari `/api/security/audit-logs`, serta halaman uji berdampingan untuk membandingkan `/api/demo/sqli-vulnerable` dan `/api/demo/sqli-secure`.
2. **Diagram Arsitektur Sistem (`docs/architecture.png`):**
   - Gambar diagram alur: Browser Klien / Apache JMeter -> Nginx + Backend Laravel 11 (Connection Pool) -> MySQL 8.0 InnoDB (`omnistore_db` + Binary Logs) -> Penyimpanan Backup (Disk Lokal + Eksternal/Cloud 3-2-1).

## 4. Target Tahap 4: Load & Stress Testing dengan Apache JMeter (`jmeter/`)
1. **Data Uji CSV Dinamis (`jmeter/*.csv` — Dilarang Memakai Satu Nilai Statis Berulang):**
   - `jmeter/users.csv`: `username,password` (`admin1,Admin@123`, `operator1,Operator@123`, `manager1,Manager@123`).
   - `jmeter/orders_search.csv`: >= 500 baris kombinasi `order_id`, `status`, dan `channel` asli dari database 1 juta baris.
   - `jmeter/checkout_items.csv`: >= 500 pasang `customer_id,product_id` yang valid dari database.
2. **Rencana Uji JMeter (`jmeter/rencana.jmx`):**
   - Wajib memiliki **4 skenario** (Thread Group / Transaction Controller) menggunakan `CSV Data Set Config`, `HTTP Header Manager` (token Bearer diambil otomatis lewat `JSON Extractor`), jeda realistis `Constant Timer` / `Gaussian Random Timer` (*Think Time*), dan `Response Assertion` (memeriksa kode HTTP 200/201 serta struktur JSON):
     - Skenario 1 (Bobot 10%): Login (`POST /api/auth/login`)
     - Skenario 2 (Bobot 60%): Pencarian & Filter Berpaginasi pada tabel 1 juta baris (`GET /api/orders`)
     - Skenario 3 (Bobot 20%): Halaman Laporan & Agregasi (`GET /api/reports/summary`)
     - Skenario 4 (Bobot 10%): Transaksi Tulis Checkout (`POST /api/orders/checkout`)
3. **Dua Profil Pengujian (Dijalankan dalam Mode Non-GUI):**
   - Format perintah wajib: `jmeter -n -t jmeter/rencana.jmx -l jmeter/hasil_stress.jtl -e -o jmeter/dashboard_report`
   - **Profil A — Load Test:** Beban normal yang diperkirakan (misalnya 20 pengguna bersamaan selama 2–3 menit).
   - **Profil B — Stepped Stress Test:** Beban dinaikkan bertahap pada **10, 25, 50, 100, dan 200 thread** (minimal **2 menit per tahap**) sampai aplikasi jenuh atau tingkat error melewati batas. (Disarankan menjalankan JMeter di laptop Dzaky menembak laptop server melalui Wi-Fi/hotspot lokal.)
4. **Metrik Wajib, Uji Konsistensi & Analisis Bottleneck:**
   - **Kriteria Lulus:** Tetapkan ambang batas yang jelas (misalnya `waktu respons p95 < 2000 ms` dan `error rate < 1%`) lalu laporkan jumlah pengguna maksimum yang masih lolos kriteria tersebut.
   - **Metrik Sisi JMeter:** Throughput (req/detik), Rata-rata, Median, `p95`, `p99`, dan Error Rate (%) pada tiap tahap thread beserta grafik Waktu Respons terhadap Jumlah Thread.
   - **Metrik Sisi MySQL & Server Saat Beban Puncak:** `SHOW GLOBAL STATUS LIKE 'Threads_connected';`, `Max_used_connections`, `Innodb_row_lock_waits`, ringkasan Slow Query Log, serta penggunaan CPU/RAM server.
   - **Bukti Konsistensi Data Pasca-Beban:** Jalankan query SQL setelah stress test selesai untuk membuktikan `SELECT COUNT(*) FROM products WHERE stock < 0` bernilai `0` dan `orders.total_amount` sesuai dengan penjumlahan `order_items.net_sales`.
   - **Analisis Bottleneck:** Identifikasi titik jenuh apakah berada di worker PHP-FPM, connection pool MySQL, disk I/O, atau *row lock* pada produk populer, lalu berikan usulan perbaikannya.

## 5. Target Tahap 7: Laporan Akhir, Slide & Video Demo (Koordinator Tim)
- **Laporan PDF Akhir:** Gabungkan bagian Tahap 1, 2, 5 (Kristian), Tahap 3, 6 (Rafi), serta Tahap 3 UI, 4 (Dzaky) lengkap dengan tabel pembagian tugas anggota dan daftar pustaka.
- **Video Demo (Maksimal 10 Menit):** Gabungkan rekaman layar yang mendemonstrasikan: (1) Aplikasi web berjalan (CRUD, pencarian berpaginasi 1 juta baris, transaksi checkout & laporan), (2) Stress test JMeter non-GUI & laporan dashboard-nya, (3) Simulasi bencana & pemulihan PITR dengan `mysqlbinlog`, serta (4) Uji hak akses RBAC dua arah, enkripsi AES & pencegahan SQL Injection.
- **Slide Presentasi:** Susun salindia ringkas untuk presentasi dan tanya jawab offline mulai minggu ke-14.
