# Laporan Tahap 4 — Load & Stress Testing dengan Apache JMeter

**Proyek:** OmniStore OMS & Analytics Hub (Tugas Besar Sistem Basis Data — Kelompok 13)  
**Cakupan:** Tahap 4 (Muhammad Dzaky — NIM 108072500068)  
**Target Pengujian:** REST API Backend Laravel 13 + Nginx + MySQL 8.0 InnoDB (`http://localhost:8000/api`) dengan dataset **1.428.500+ baris** (`orders`: 350.000+, `order_items`: 1.050.000+, `customers`: 25.000, `products`: 3.500).

---

## 1. Spesifikasi Lingkungan & Konfigurasi Pengujian

Pengujian dijalankan dalam mode **Non-GUI** (`jmeter -n -t jmeter/rencana.jmx ... -e -o ...`) menggunakan skrip otomasi [run_tests.ps1](../jmeter/run_tests.ps1).

| Komponen | Spesifikasi / Konfigurasi Terukur |
| :--- | :--- |
| **Mesin Uji (Host)** | ASUS Vivobook S 14 M5406UA (`Windows 11 Home 10.0.26300`) |
| **CPU** | AMD Ryzen 7 8845HS w/ Radeon 780M Graphics (`8 core / 16 logical`) |
| **RAM Host / Limit Docker** | `9.8 GB` host / `1.915 GiB` limit per container |
| **Storage** | `SAMSUNG MZVL8512HELU-00BTW` (477 GB NVMe SSD, ~28.9 GB kosong) |
| **Java & Apache JMeter** | OpenJDK Temurin `25.0.5.1 LTS` + Apache JMeter `5.6.3` (Heap `-Xms512m -Xmx2g`) |
| **Docker Engine** | Docker `29.10.1` (`omnistore_mysql`, `omnistore_backend`, `omnistore_nginx`, `omnistore_phpmyadmin`) |
| **DBMS** | MySQL `8.0.46` (`InnoDB`, `max_connections=300`, `innodb_buffer_pool_size=128MB`, `slow_query_log=1`, `long_query_time=0.5s`) |
| **Backend & PHP-FPM** | Laravel 13 + PHP `8.4.28` (`pm=dynamic`, `pm.max_children=50`, `pm.start_servers=10`, `pm.max_requests=500`) |
| **Web Server / Gateway** | Nginx `1.31.11` (`nginx:alpine`) |
| **Batas Timeout Klien** | Connect timeout `10.000 ms` (10 detik), Response timeout `30.000 ms` (30 detik) |

---

## 2. Desain Uji JMeter & Kriteria Lulus

### A. Skenario & Data Uji Dinamis
Seluruh aset berada di folder [jmeter/](../jmeter/):
- [users.csv](../jmeter/users.csv): 3 akun (`admin1`, `operator1`, `manager1`) untuk skenario login.
- [orders_search.csv](../jmeter/orders_search.csv): **800 baris acak** kombinasi `search` (order_id penuh, prefix 9 karakter, atau kosong), `status`, dan `channel` asli dari tabel `orders`.
- [checkout_items.csv](../jmeter/checkout_items.csv): **800 pasang** `customer_id,product_id` acak dari produk berstok besar (`>= 4500`).
- [rencana.jmx](../jmeter/rencana.jmx): Menggunakan `CSV Data Set Config`, `JSON Extractor` (`Bearer` token per thread pada fase `Setup`), `Gaussian Random Timer` (Think Time `300 ± 100 ms`), serta `Response Assertion` (HTTP 200/201 + validasi struktur JSON). Distribusi beban menggunakan `ThroughputController`:
  1. **S1 Login (10%):** `POST /api/auth/login` (multi-role dari `users.csv`)
  2. **S2 Cari Pesanan (60%):** `GET /api/orders?page=...&limit=20&status=...&channel=...&search=...`
  3. **S3 Laporan Summary (20%):** `GET /api/reports/summary` (memakai token `admin1` sesuai RBAC)
  4. **S4 Checkout (10%):** `POST /api/orders/checkout` (memakai token `admin1` sesuai RBAC, transaksi `SELECT ... FOR UPDATE`)

### B. Kriteria Lulus (Pass Criteria)
Suatu tahap beban dinyatakan **LULUS** apabila memenuhi kedua syarat berikut secara bersamaan:
- **Waktu Respons Persentil ke-95 (`p95`)** `< 2.000 ms`
- **Error Rate** `< 1%`

**Catatan Penanganan Query Yatim Antar-Tahap:**  
Saat JMeter memutus koneksi HTTP pada timeout `30 detik` untuk `/api/reports/summary`, worker PHP-FPM dan query MySQL di belakang layar tetap berjalan hingga ratusan detik. Agar tahap berikutnya pada Stepped Stress Test tidak mewarisi penumpukan beban dari tahap sebelumnya, skrip [run_tests.ps1](../jmeter/run_tests.ps1) me-restart container `omnistore_backend` dan menghentikan query `SELECT` yatim milik `omnistore_app` **hanya setelah** satu tahap selesai dan seluruh metriknya terekam. Selama 120 detik tiap tahap berjalan, seluruh efek antrean dan penumpukan worker terjadi apa adanya.

---

## 3. Hasil Profil A — Load Test (20 Thread, 120 Detik)

Folder artefak: `jmeter/hasil/load_20261215_191740/load_20thr/` (termasuk `dashboard_report/index.html`).

### A. Ringkasan Gabungan & Per Skenario

| Skenario | Sampel | Throughput (req/s) | Avg (ms) | Median (ms) | p95 (ms) | p99 (ms) | Max (ms) | Error (%) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **TOTAL (tanpa Setup)** | **217** | **1,84** | **10.700,4** | **6.101** | **30.007** | **30.017** | **30.022** | **21,66%** |
| Setup - Login Admin | 20 | 1,06 | 722,2 | 192 | 2.290 | 2.829 | 2.829 | 0,00% |
| S1 Login | 22 | 0,20 | 3.590,9 | 2.260 | 9.597 | 9.998 | 9.998 | 0,00% |
| S2 Cari Pesanan | 132 | 1,12 | 6.065,1 | 4.550 | 20.814 | 30.003 | 30.007 | 3,03% |
| **S3 Laporan Summary** | **43** | **0,37** | **30.004,9** | **30.002** | **30.017** | **30.022** | **30.022** | **100,00%** |
| S4 Checkout | 20 | 0,18 | 7.609,5 | 7.904 | 19.412 | 19.768 | 19.768 | 0,00% |

- Seluruh **47 error** (`43` dari S3 + `4` dari S2) adalah `SocketTimeoutException` (melewati batas 30 detik), tanpa ada HTTP 4xx/5xx.
- Pada 20 thread bersamaan, `S1 Login` dan `S4 Checkout` masih `0%` error, namun latensinya ikut melambung menjadi beberapa detik akibat persaingan CPU dan I/O dari query `/api/reports/summary`.

---

## 4. Hasil Profil B — Stepped Stress Test (10, 25, 50, 100, 200 Thread × 120 Detik)

Folder artefak: `jmeter/hasil/stress_20261215_193338/` (masing-masing tahap memiliki `hasil.jtl`, `dashboard_report/index.html`, `metrik_mysql.csv`, `docker_stats.csv`, dan `slow_query_log.txt`).

### A. Ringkasan Gabungan (TOTAL per Tahap)

| Tahap | Thread | Sampel | Throughput (req/s) | Avg (ms) | Median (ms) | p95 (ms) | p99 (ms) | Error (%) | Status Kriteria |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `step_010thr` | 10 | 156 | 1,32 | 7.617,0 | 1.661 | 30.002 | 30.003 | 19,23% | Tidak Lulus |
| `step_025thr` | 25 | 295 | 2,51 | 10.851,5 | 2.545 | 30.002 | 30.003 | 31,19% | Tidak Lulus |
| `step_050thr` | 50 | 399 | 3,66 | 15.191,9 | 30.001 | 30.016 | 30.017 | 50,13% | Tidak Lulus |
| `step_100thr` | 100 | 595 | 5,03 | 19.563,2 | 30.001 | 30.003 | 30.004 | 63,03% | Tidak Lulus |
| `step_200thr` | 200 | 911 | 7,66 | 23.820,7 | 30.001 | 30.003 | 30.003 | 76,18% | Tidak Lulus |

**Jumlah Thread Maksimum yang Lolos Kriteria Agregat:** **0 thread** (pada beban terendah 10 thread sekalipun, p95 sudah `30.002 ms` dan error `19,23%` karena 100% request **S3 Laporan Summary** selalu melewati timeout 30 detik).  
**Seluruh 100% error** pada kelima tahap (`30`, `92`, `200`, `390`, `747` error) berasal dari `SocketTimeoutException` (timeout 30 detik), bukan HTTP 500 atau kegagalan database.

### B. Rincian Per Skenario (S1–S4) pada Setiap Tahap

Tabel berikut memperlihatkan kontras tajam antara endpoint ringan (`S1`, `S2`, `S4`) dengan endpoint berat (`S3`):

| Tahap (Thread) | S1 Login (Avg / Med / Err) | S2 Cari Pesanan (Avg / Med / Err) | S3 Laporan Summary (Avg / Med / Err) | S4 Checkout (Avg / Med / Err) |
| :--- | :--- | :--- | :--- | :--- |
| **10 Thread** | `1.543 ms` / `662 ms` / **0%** | `2.458 ms` / `880 ms` / **0%** | `30.001 ms` / `30.001 ms` / **100%** | `1.968 ms` / `1.379 ms` / **0%** |
| **25 Thread** | `6.671 ms` / `1.052 ms` / **19,35%** | `6.729 ms` / `1.909 ms` / **15,85%** | `30.002 ms` / `30.002 ms` / **100%** | `3.318 ms` / `2.427 ms` / **4,00%** |
| **50 Thread** | `12.224 ms` / `172 ms` / **40,48%** | `12.269 ms` / `986 ms` / **40,16%** | `30.004 ms` / `30.002 ms` / **100%** | `7.360 ms` / `75 ms` / **24,24%** |
| **100 Thread** | `17.133 ms` / `30.001 ms` / **54,69%** | `17.192 ms` / `30.001 ms` / **54,64%** | `30.002 ms` / `30.002 ms` / **100%** | `17.601 ms` / `30.001 ms` / **55,56%** |
| **200 Thread** | `22.721 ms` / `30.002 ms` / **72,28%** | `22.395 ms` / `30.001 ms` / **70,89%** | `30.002 ms` / `30.002 ms` / **100%** | `22.924 ms` / `30.001 ms` / **70,31%** |

> **Observasi Penting:** Pada **10 thread**, skenario `S1`, `S2`, dan `S4` seluruhnya **0% error** dengan median di bawah `1,4 detik` (`662 ms`, `880 ms`, `1.379 ms`). Namun begitu jumlah thread dinaikkan ke `25` dan `50` (`pm.max_children = 50`), worker PHP-FPM mulai penuh oleh request `S3` yang menggantung, sehingga `S1`, `S2`, dan `S4` ikut mengalami efek domino hingga error `~70%` pada `200` thread.

### C. Grafik Waktu Respons, Throughput & Error Rate

![Grafik Stepped Stress Test OmniStore](grafik_stress_test.png)

*(File grafik juga tersimpan di [jmeter/grafik_stress_test.png](../jmeter/grafik_stress_test.png).)*

---

## 5. Metrik MySQL & Resource Container (`docker stats`) Saat Beban Berjalan

| Tahap Uji | `Threads_connected` (Puncak) | `Threads_running` (Puncak) | `Max_used_connections` | `Innodb_row_lock_waits` | Slow Query Baru (Avg / Max) | MySQL CPU% Puncak | MySQL RAM Akhir | Backend CPU% Puncak | Backend RAM Akhir |
| :--- | ---: | ---: | ---: | ---: | :--- | ---: | ---: | ---: | ---: |
| **Load 20** | 51 | 52 | 53 | 2 | 288 (`3,81s` / `29,00s`) | 613,97% | 903,1 MiB | 38,90% | 156,8 MiB |
| **Stress 10** | 40 | 38 | 53 | 2 | 131 (`9,96s` / `130,40s`) | 692,01% | 387,0 MiB | 17,40% | 100,4 MiB |
| **Stress 25** | 63 | 61 | 63 | 2 | 258 (`27,81s` / `301,64s`) | 1222,64% | 848,4 MiB | 22,23% | 86,1 MiB |
| **Stress 50** | 52 | 52 | 63 | 2 | 42 (`3,51s` / `27,94s`) | 1124,55% | 671,4 MiB | 56,54% | 138,5 MiB |
| **Stress 100** | 52 | 52 | 63 | 2 | 162 (`1,13s` / `2,77s`) | 645,53% | 635,6 MiB | 27,71% | 136,9 MiB |
| **Stress 200** | 68 | 52 | 68 | 2 | 280 (`1,60s` / `5,91s`) | 321,41% | 904,6 MiB | 37,12% | 139,6 MiB |

- **Koneksi MySQL aman di bawah batas:** `Max_used_connections` tertinggi hanya `68` dari kapasitas `max_connections = 300`, karena dibatasi oleh pool worker PHP-FPM (`pm.max_children = 50`).
- **Row Lock rendah:** `Innodb_row_lock_waits` tetap `2` (tidak naik selama seluruh Stress Test) karena `checkout_items.csv` menyebar ke 410 produk berstok besar (`>= 4500`) dan penguncian `SELECT ... FOR UPDATE` berlangsung cepat (`~75 ms` median saat worker belum tersaturasi).
- **Saturasi CPU multi-core MySQL:** Pada `25` dan `50` thread, CPU MySQL melonjak hingga **1.124%–1.222%** (memakai ~11–12 dari 16 logical thread CPU) untuk memindai jutaan baris secara bersamaan.

### Ringkasan Slow Query Log
Dua pola query utama yang tercatat di `mysql-slow.log` (`long_query_time = 0.5s`):
1. **Query Laporan (`ReportController::summary`):**
   - `select p.product_id, ... SUM(oi.quantity) ... from order_items inner join products ... group by ... order by total_units_sold desc limit 10` — memeriksa `1.053.543` baris, tercatat hingga **`301,64 detik`** pada 25 thread.
   - `select DATE_FORMAT(o.order_date, '%Y-%m') AS month, COUNT(DISTINCT o.order_id) ... from orders inner join order_items ... group by DATE_FORMAT(...)` — memeriksa `1.750.102` baris, tercatat hingga **`285,58 detik`**.
2. **Query Hitung Paginasi (`OrderController::index`):**
   - `select count(*) as aggregate from orders where order_status = ... and sales_channel = ...` — memeriksa `91.554–100.389` baris, memakan `0,75–1,14 detik` di bawah beban tinggi karena `paginate()` menghitung ulang total baris di setiap permintaan halaman.

---

## 6. Bukti Konsistensi Data Pasca-Beban

Dijalankan setelah seluruh tahap Load Test & Stepped Stress Test selesai (`2026-12-15 19:53:22`, tersimpan di `jmeter/hasil/stress_20261215_193338/konsistensi_data.txt`). Sepanjang rangkaian uji, transaksi checkout (`S4`) berhasil membuat **123 pesanan baru** (dari `350.004` menjadi `350.127` order).

| Pemeriksaan SQL | Hasil | Syarat | Status |
| :--- | :---: | :---: | :--- |
| `SELECT COUNT(*) FROM products WHERE stock < 0;` | **0** | `0` | **LULUS** |
| `SELECT COUNT(*) FROM (SELECT o.order_id FROM orders o LEFT JOIN order_items oi ON oi.order_id = o.order_id GROUP BY o.order_id, o.total_amount HAVING ABS(o.total_amount - COALESCE(SUM(oi.net_sales),0)) > 0.01) t;` | **0** | `0` | **LULUS** |
| `SELECT COUNT(*) FROM order_items oi LEFT JOIN orders o ON o.order_id = oi.order_id WHERE o.order_id IS NULL;` | **0** | `0` | **LULUS** |
| `SELECT COUNT(*) FROM order_items oi LEFT JOIN products p ON p.product_id = oi.product_id WHERE p.product_id IS NULL;` | **0** | `0` | **LULUS** |

- **Jumlah baris akhir:** `orders = 350.127`, `order_items = 1.050.127`, `products = 3.500`.
- **Kesimpulan integritas:** Mekanisme transaksi InnoDB + `SELECT ... FOR UPDATE` di `OrderController::checkout` terbukti **100% aman dari race condition, stok negatif, maupun ketidaksesuaian total harga**, meskipun server berada di bawah tekanan ekstrem hingga 200 thread.

---

## 7. Analisis Bottleneck & Usulan Perbaikan

### A. Akar Penyebab Bottleneck Utama
1. **Full-Table Scan & Agregasi Real-Time pada `/api/reports/summary` (Bottleneck #1):**  
   Setiap panggilan `GET /api/reports/summary` mengeksekusi 3 query agregasi berat sekaligus atas `350.000` baris `orders` × `1.050.000` baris `order_items` (termasuk fungsi non-SARGable `DATE_FORMAT(o.order_date, '%Y-%m')` dan `COUNT(DISTINCT o.order_id)`). Dalam kondisi sepi tanpa beban lain, endpoint ini sudah memakan **47–53 detik** — otomatis gagal terhadap batas `p95 < 2 detik` bahkan pada 1 pengguna.
2. **Saturasi Worker PHP-FPM (`pm.max_children = 50`) & Efek Domino "Orphan Query Pileup":**  
   Ketika JMeter (atau browser klien) memutus koneksi setelah timeout `30 detik`, **PHP-FPM dan MySQL tidak menghentikan query yang sedang berjalan**. Pada saat pengujian Load Test 20 thread dihentikan, teramati **42 query `SELECT` yatim** terus berjalan di MySQL selama **> 624 detik** (Block I/O 62,9 GB). Pada Stress Test `50–200` thread, seluruh `50` worker PHP-FPM cepat terisi penuh oleh request laporan yang menggantung, sehingga endpoint ringan seperti `S1 Login`, `S2 Cari Pesanan`, dan `S4 Checkout` ikut antre dan terkena timeout (`error ~40%–76%`).
3. **`innodb_buffer_pool_size = 128 MB` Terlalu Kecil untuk Dataset 1,42 Juta Baris:**  
   Ukuran tabel + indeks `orders` dan `order_items` mencapai `~275 MB` (`order_items`: ~195 MB, `orders`: ~81 MB). Dengan buffer pool default hanya `128 MB`, seluruh tabel tidak muat di RAM sehingga setiap agregasi dan scan memicu disk I/O berat terus-menerus (terlihat dari CPU MySQL >1.100% dan `slow_query` memuncak hingga 301 detik).
4. **Query `COUNT(*)` pada Paginasi `GET /api/orders`:**  
   `DB::table('orders')->paginate()` menjalankan `SELECT COUNT(*)` di setiap request halaman. Untuk filter populer (misal `Completed` + `Mobile App`), MySQL harus menghitung ~100.000 baris per request (`0,75–1,14s` saat terbebani).

### B. Usulan Perbaikan Konkret (Prioritas Tertinggi → Terendah)
1. **Caching & Pre-Aggregated Summary Table untuk `/api/reports/summary`:**
   - Simpan hasil agregasi bulanan, top 10 produk, dan channel breakdown di **cache Laravel (Redis / file cache TTL 5–15 menit)** atau **tabel ringkasan terjadwal** (`monthly_sales_summary`, `product_sales_summary`) yang diperbarui periodik / inkremental. Waktu respons akan turun dari **~50 detik** menjadi **< 10 ms**.
2. **Perbesar `innodb_buffer_pool_size` di `mysql/my.cnf`:**
   - Naikkan dari `128M` ke minimal **`512M` – `1G`** (sesuai kapasitas container/server) agar seluruh working set data dan indeks `orders` + `order_items` berada di memori (RAM).
3. **Terapkan Batas Eksekusi Query MySQL & Timeout PHP (`MAX_EXECUTION_TIME`):**
   - Tambahkan batas waktu query di MySQL (`max_execution_time = 15000` ms pada level sesi/query) dan `max_execution_time` PHP agar query yang kliennya sudah timeout tidak terus hidup ratusan detik menyandera worker.
4. **Optimasi Paginasi `GET /api/orders` (`simplePaginate` / Cursor Pagination):**
   - Ganti `->paginate()` dengan `->simplePaginate()` atau `cursorPaginate()` untuk eksplorasi dataset 1 juta+ baris guna menghilangkan beban `SELECT COUNT(*)` di setiap perpindahan halaman, dan tambahkan **covering index** untuk query analitik.
