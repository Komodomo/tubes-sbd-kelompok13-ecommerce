# Product Requirements Document (PRD) — Cakupan: Desain ERD, Generator Data 1 Juta Baris & Backup/PITR

## 1. Konteks Proyek & Batas Kepemilikan Direktori
- **Nama Proyek:** OmniStore OMS & Analytics Hub (Tugas Besar Sistem Basis Data - Kelompok 13)
- **Repositori:** `tubes-sbd-kelompok13-ecommerce`
- **Pemilik PRD Ini:** Kristian Gideon Lakaina (NIM: 108072500032)
- **Aturan Ketat Kepemilikan Folder (WAJIB DIPATUHI):**
  - **BOLEH DIBUAT / DIEDIT:** `scripts/*`, `docs/erd.*`, `docs/sample_dump_1000.sql`, dan `docs/laporan_tahap_1_2_5.md`.
  - **DILARANG DIUBAH (Milik Anggota Lain):** `docker-compose.yml`, `mysql/*`, `nginx/*`, `database/*`, `backend/*` (Rafi), serta `frontend/*` dan `jmeter/*` (Dzaky).
- **Target Tahap Rubrik:** Tahap 1 (Desain Database & ERD), Tahap 2 (Data 1 Juta Baris), Tahap 5 (Backup & Point-in-Time Recovery), dan Tahap 7 (Dump Sampel & Draf Laporan Tahap 1, 2, 5).

## 2. Lingkungan Database & Kontrak Skema (Referensi Read-Only)
- **DBMS:** MySQL 8.0 (`InnoDB`), sudah dikonfigurasi melalui `docker-compose.yml` dengan `log_bin=ON`, `binlog_format=ROW`, dan `local_infile=1`.
- **Nama Database:** `omnistore_db` (tercantum di `.env`).
- **6 Tabel Ternormalisasi (dari `database/schema.sql`):**
  1. `customers` (`customer_id` PK contoh `CUST-000001`, `customer_name`, `customer_age`, `gender`, `customer_segment` ENUM[`Consumer`,`Premium`,`VIP`,`Business`], `customer_city`, `customer_state`, `customer_country`, `region`, `customer_postal_code`, `customer_acquisition_cost`, `phone_encrypted`, `created_at`)
  2. `products` (`product_id` PK contoh `PROD-000001`, `product_name`, `product_category`, `product_subcategory`, `brand`, `supplier`, `unit_price`, `product_cost`, `stock` UNSIGNED INT >= 0, `product_rating`, `created_at`)
  3. `orders` (`order_id` PK contoh `ORD-000001`, `customer_id` FK, `order_date`, `order_time`, `order_status` ENUM[`Completed`,`Pending`,`Cancelled`,`Returned`], `sales_channel` ENUM[`Mobile App`,`Website`,`Social Media`,`Marketplace`], `payment_method`, `payment_status`, `currency`, `shipping_method`, `warehouse`, `total_amount`, `created_at`)
  4. `order_items` (`order_item_id` AUTO_INCREMENT PK, `order_id` FK, `product_id` FK, `quantity` > 0, `unit_price`, `discount_amount`, `tax_amount`, `shipping_cost`, `net_sales`, `profit`)
  5. `users` (`user_id`, `username`, `password_hash`, `role`) — sudah terisi `admin1`, `operator1`, `manager1`.
  6. `audit_logs` (`log_id`, `table_name`, `action_type`, `record_id`, `changed_by`, `old_data`, `new_data`, `changed_at`).

## 3. Target Tahap 1: Narasi Studi Kasus & ERD Ternormalisasi
1. **Deskripsi Studi Kasus (`docs/laporan_tahap_1_2_5.md`):**
   - Jelaskan domain operasional e-commerce multi-channel (pengembangan dari Group Assignment #1), siapa penggunanya (`admin`, `operator`, `manager`), serta informasi utama yang paling sering dibutuhkan.
   - Jelaskan alasan skema lama 3 tabel dari Group Assignment #1 dinormalisasi menjadi 6 tabel (menambahkan tabel master `products` beserta kolom `stock`, menghapus duplikasi kolom demografi pelanggan dari `orders`, memperbaiki tipe data numerik, dan menetapkan kardinalitas `1 : 1..N` dari `orders` ke `order_items`).
2. **Diagram ERD (`docs/erd.png` + file sumber):**
   - Gambar ERD notasi Crow's Foot yang menampilkan seluruh 6 tabel, atribut lengkap, Primary Key (PK), Foreign Key (FK), dan kardinalitas antar tabel.

## 4. Target Tahap 2: Generator Data Realistis >= 1.000.000 Baris (`scripts/generate_data.py`)
1. **Target Jumlah Baris (Sesuai Syarat Minimum Panduan):**
   - `customers`: **25.000 baris** (menggunakan seluruh 25.000 baris dari `raw_dataset/customer_master.csv` ditambah nomor telepon sampel terenkripsi AES).
   - `products`: **3.500 baris** (syarat minimal >= 3.000 baris master; menggabungkan 1.175 baris dari `raw_dataset/product_catalog.csv` + 2.325 produk sintetis via Faker; atur `stock` awal secara acak antara `500` sampai `5000` agar stok tidak langsung habis saat uji beban JMeter).
   - `orders`: **350.000 baris** (syarat minimal >= 5.000 baris transaksi lain; menggabungkan 138.116 baris dari `raw_dataset/ecommerce_sales_customer_analytics_150k.csv` + 211.884 pesanan sintetis).
   - `order_items`: **1.050.000 baris** (syarat minimal >= 1.000.000 baris tabel besar; menggabungkan 397.569 baris dari `raw_dataset/order_items.csv` + 652.431 item sintetis; hitung ulang `orders.total_amount` agar nilainya cocok dengan total `net_sales`).
2. **Aturan Distribusi Tidak Seragam & Integritas Data:**
   - Terapkan pembobotan Zipf/Pareto agar 20% produk terpopuler menyumbang sekitar 70% transaksi, jam pesanan ramai menumpuk pada pukul 18.00–22.00, dan lonjakan musiman terjadi pada bulan November–Desember.
   - Pastikan 100% Foreign Key valid (tidak ada baris yatim / *orphan rows*).
   - Ekspor hasil generate ke file CSV sementara (`raw_dataset/generated_*.csv`) lalu muat ke MySQL menggunakan `LOAD DATA LOCAL INFILE` (atau batch `executemany` berkecepatan tinggi) setelah mengosongkan data sampel awal (`SET FOREIGN_KEY_CHECKS=0`).
3. **Bukti Metrik yang Wajib Disimpan:**
   - Screenshot lama waktu eksekusi skrip generator (dalam detik/menit).
   - Screenshot hasil `SELECT COUNT(*)` pada keenam tabel yang membuktikan `order_items` berisi >= 1.000.000 baris.
   - Screenshot ukuran tabel dan indeks melalui query:
     `SELECT table_name, table_rows, ROUND(data_length/1024/1024, 2) AS data_mb, ROUND(index_length/1024/1024, 2) AS index_mb FROM information_schema.TABLES WHERE table_schema = 'omnistore_db';`

## 5. Target Tahap 5: Backup & Point-in-Time Recovery (PITR) pada 1 Juta Baris
Jalankan secara berurutan pada database yang sudah berisi 1.050.000 baris dan ambil screenshot terminal pada setiap langkah:
1. **Rencana Backup:** Tetapkan target RPO (misalnya 15 menit) dan RTO (misalnya 30 menit) beserta alasan bisnisnya, lalu buat tabel jadwal backup 1 minggu (Full, Differential, Incremental; mode Hot/Cold; lokasi simpan) yang memenuhi **Aturan 3-2-1**.
2. **Full Backup:**
   - Jalankan `mysqldump -u root -p --single-transaction --routines --triggers --source-data=2 omnistore_db > full_backup.sql`.
   - Catat lama waktu proses dan ukuran file hasil backup (`ls -lh` atau `Get-Item`).
3. **Backup Perubahan via Binary Log:**
   - Pastikan `SHOW BINARY LOG STATUS;` menunjukkan `binlog_format = ROW`.
   - Tambahkan 5–10 transaksi pesanan baru ke `omnistore_db` (catat waktu dan posisi binlog sebelum dan sesudah).
   - Jalankan `FLUSH BINARY LOGS;` dan salin file binlog aktif keluar kontainer sebagai backup perubahan.
4. **Simulasi Bencana:**
   - Catat waktu tepat sebelum penghapusan (`SELECT NOW();`), lalu jalankan query perusak pada tabel besar (misalnya `DELETE FROM order_items WHERE order_id LIKE 'ORD-3500%';` atau `DROP TABLE order_items;`).
5. **Point-in-Time Recovery (PITR) & Verifikasi:**
   - Pulihkan `full_backup.sql` ke database pemulihan (`omnistore_recovery` atau `omnistore_db` yang baru), lalu jalankan ulang binary log hingga tepat sebelum waktu/posisi bencana:
     `mysqlbinlog --stop-datetime="YYYY-MM-DD HH:MM:SS" binlog.00000X | mysql -u root -p omnistore_db`
   - Buktikan jumlah baris dan hasil `CHECKSUM TABLE customers, products, orders, order_items;` 100% sama dengan kondisi sebelum bencana.
   - Ukur RTO aktual (lama full restore + replay binlog), bandingkan dengan target RTO, serta jelaskan penyebab jika meleset dan cara memperbaikinya.
6. **Skrip Backup Otomatis dengan Rotasi (`scripts/backup_rotate.sh` & `scripts/backup_rotate.ps1`):**
   - Buat skrip backup terjadwal (kompatibel cron / Windows Task Scheduler) yang menjalankan `mysqldump --single-transaction --routines --triggers`, memberi cap waktu pada nama file, dan otomatis menghapus file backup yang lebih lama dari 7 hari.

## 6. Target Tahap 7: Dump Sampel Kecil (`docs/sample_dump_1000.sql`)
- Ekspor dump SQL ringan (~1.000 baris total) menggunakan `mysqldump` dengan opsi `--where="1=1 LIMIT 1000"` agar dosen dapat memeriksa/mengimpor contoh data dengan mudah (**JANGAN pernah mengunggah dump 1 juta baris ke GitHub/LMS**).
