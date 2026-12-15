# Laporan Teknis Tahap 1, 2, dan 5 — OmniStore OMS & Analytics Hub

- **Proyek:** OmniStore OMS & Analytics Hub (Tugas Besar Sistem Basis Data — Kelompok 13)
- **Repositori:** `tubes-sbd-kelompok13-ecommerce`
- **Penyusun:** Kristian Gideon Lakaina (NIM: 108072500032)
- **Cakupan Dokumen:** Tahap 1 (Studi Kasus, Normalisasi, & Desain ERD), Tahap 2 (Generator Data ≥ 1.000.000 Baris), dan Tahap 5 (Rencana Backup, Simulasi Bencana, & Point-in-Time Recovery)
- **DBMS & Lingkungan:** MySQL 8.0 (`InnoDB`), `log_bin=ON`, `binlog_format=ROW`, `local_infile=ON`

> **Catatan Kontribusi Tim:** Skema basis data (`database/schema.sql`), data awal contoh (`database/seed_sample.sql`), dan konfigurasi MySQL (`mysql/my.cnf`) disusun oleh **Rafi Mahendra** dan digunakan sebagai acuan bersama oleh seluruh anggota tim.

---

## Tahap 1: Studi Kasus, Normalisasi Skema, dan Desain ERD

### 1.1 Deskripsi Studi Kasus & Domain Operasional

**OmniStore OMS & Analytics Hub** adalah sistem manajemen pesanan (*Order Management System*) sekaligus pusat analitik penjualan untuk operasi *e-commerce* multi-kanal. Sistem ini merupakan pengembangan dari skema dasar pada *Group Assignment #1* agar mampu menampung skala transaksi ratusan ribu pesanan dan jutaan baris item produk dengan integritas data yang terjaga.

Secara operasional, OmniStore melayani empat kanal penjualan utama (`sales_channel`):
1. `Mobile App`
2. `Website`
3. `Social Media`
4. `Marketplace`

Transaksi masuk dari berbagai pelanggan lintas wilayah (`region`, `customer_country`, `customer_state`, `customer_city`), diproses melalui gudang pengiriman (`warehouse` seperti `WH-003`, `WH-005`, `WH-010`, `WH-015`), dengan beragam metode pembayaran (`payment_method`) serta layanan pengiriman (`shipping_method`). Selain mencatat transaksi, sistem juga memantau stok produk secara *real-time* dan merekam jejak perubahan data sensitif untuk kebutuhan audit keamanan.

### 1.2 Pengguna Sistem & Kebutuhan Informasi Utama

Berdasarkan tabel `users` dan desain peran aplikasi, terdapat tiga kelompok pengguna utama dengan kebutuhan informasi yang berbeda:

| Peran (`role`) | Akun Contoh | Tanggung Jawab Operasional | Informasi Utama yang Paling Sering Dibutuhkan |
| :--- | :--- | :--- | :--- |
| **`admin`** | `admin1` | Administrasi akun pengguna, pemeliharaan sistem, backup & pemulihan database, serta pengawasan keamanan. | Daftar akun & hak akses (`users`), jejak perubahan data (`audit_logs`), status kapasitas tabel, serta posisi binary log untuk backup/PITR. |
| **`operator`** | `operator1` | Pengelolaan pesanan harian, pembaruan status pesanan (`Pending`, `Completed`, `Cancelled`, `Returned`), dan pengecekan stok barang. | Detail item per pesanan (`order_items`), ketersediaan `stock` pada `products`, alamat & segmen pelanggan (`customers`), serta status pembayaran dan gudang pengirim. |
| **`manager`** | `manager1` | Pemantauan kinerja bisnis, evaluasi margin keuntungan, dan analisis tren penjualan lintas kanal. | Total pendapatan (`net_sales`, `total_amount`) dan `profit` per kanal (`sales_channel`), performa produk terlaris, tren musiman (`order_date`), serta kontribusi segmen pelanggan (`Consumer`, `Premium`, `VIP`, `Business`). |

### 1.3 Alasan Normalisasi Skema (GA #1 3 Tabel → 6 Tabel 3NF)

Pada skema lama *Group Assignment #1* (3 tabel) dan berkas mentah (`raw_dataset/ecommerce_sales_customer_analytics_150k.csv`), data transaksi masih menyimpan atribut pelanggan berulang kali di setiap baris pesanan. Skema tersebut dinormalisasi menjadi **6 tabel berbentuk Normal Ketiga (3NF)** di `database/schema.sql` dengan alasan teknis berikut:

1. **Menghapus Duplikasi Demografi Pelanggan dari `orders`:**
   - Pada data mentah, kolom seperti `customer_name`, `customer_age`, `gender`, `customer_segment`, `customer_city`, `customer_state`, `customer_country`, `region`, dan `customer_postal_code` diulang di setiap pesanan.
   - Pemisahan ke tabel master `customers` menghilangkan redundansi penyimpanan, mencegah *update anomaly* (jika alamat pelanggan berubah, cukup diperbarui di satu baris `customers`), dan mencegah *delete anomaly* (data pelanggan tidak hilang meski pesanannya dihapus).
2. **Menambahkan Tabel Master `products` dan Kontrol Stok (`stock`):**
   - Katalog produk (`product_name`, `product_category`, `product_subcategory`, `brand`, `supplier`, `unit_price`, `product_cost`, `product_rating`) dipisahkan ke tabel `products`.
   - Kolom `stock INT UNSIGNED NOT NULL DEFAULT 100` dengan `CONSTRAINT chk_products_stock CHECK (stock >= 0)` memastikan stok tidak pernah bernilai negatif saat terjadi transaksi konkuren.
3. **Memisahkan `orders` dan `order_items` (`1 : 1..N`) dengan *Surrogate Primary Key*:**
   - Satu pesanan (`orders`) dapat berisi banyak item produk (`order_items`), yang secara konseptual memecah relasi *Many-to-Many* antara `orders` dan `products`.
   - `order_items` menggunakan *surrogate PK* `order_item_id BIGINT UNSIGNED AUTO_INCREMENT` karena dataset mentah (`raw_dataset/order_items.csv`) memiliki pasangan `(order_id, product_id)` yang muncul lebih dari satu kali dalam satu pesanan.
   - Aturan `CONSTRAINT chk_order_items_quantity CHECK (quantity > 0)` mencegah pencatatan item transaksi dengan jumlah nol atau negatif.
4. **Perbaikan Tipe Data & Perlindungan PII:**
   - Nilai moneter (`unit_price`, `product_cost`, `discount_amount`, `tax_amount`, `shipping_cost`, `net_sales`, `profit`, `total_amount`, `customer_acquisition_cost`) menggunakan tipe `DECIMAL` presisi tetap agar bebas dari galat pembulatan *floating-point*.
   - Nilai terkontrol memakai `ENUM` (`customer_segment`, `order_status`, `sales_channel`, `role`, `action_type`), tanggal/waktu memakai `DATE`, `TIME`, dan `TIMESTAMP`.
   - Nomor telepon pelanggan disimpan pada `phone_encrypted VARBINARY(255)` (enkripsi AES-256-CBC) untuk melindungi data pribadi sensitif (*PII*).
5. **Penambahan Tabel Autentikasi (`users`) dan Audit Keamanan (`audit_logs`):**
   - `users` menyimpan kredensial login dengan `password_hash` (`bcrypt`) dan `UNIQUE KEY uq_users_username (username)`.
   - `audit_logs` merekam aksi `INSERT`, `UPDATE`, dan `DELETE` beserta `old_data` dan `new_data` bertipe `JSON`. Tabel ini sengaja tidak diberi *Foreign Key* keras ke tabel transaksi/pengguna agar jejak historis audit tetap utuh meskipun data aslinya diubah atau dihapus.

### 1.4 Ringkasan 6 Tabel, Relasi, dan Aturan Integritas

| No | Tabel | Jenis | Primary Key | Foreign Key | Aturan Integritas & Indeks Utama |
| :-: | :--- | :--- | :--- | :--- | :--- |
| 1 | `customers` | Master | `customer_id` | — | `ENUM` pada `customer_segment`; `phone_encrypted` (`VARBINARY(255)`). |
| 2 | `products` | Master | `product_id` | — | `CHECK (stock >= 0)` mencegah stok negatif. |
| 3 | `orders` | Transaksi (Header) | `order_id` | `customer_id` → `customers` | `ON UPDATE CASCADE`, `ON DELETE RESTRICT`; komposit indeks `(order_status, sales_channel, order_date)` dan indeks `customer_id`. |
| 4 | `order_items` | Transaksi (Detail) | `order_item_id` (AI) | `order_id` → `orders`<br>`product_id` → `products` | `CHECK (quantity > 0)`; `order_id` (`ON DELETE CASCADE`), `product_id` (`ON DELETE RESTRICT`). |
| 5 | `users` | Auth Aplikasi | `user_id` (AI) | — | `UNIQUE (username)`; `role ENUM('admin','operator','manager')`. |
| 6 | `audit_logs` | Audit Trail | `log_id` (AI) | — | Kolom `JSON` (`old_data`, `new_data`); indeks `(table_name, changed_at)`. |

### 1.5 Diagram ERD (Notasi Crow's Foot)

Diagram berikut menggambarkan keenam tabel di atas beserta atribut, kunci (`PK`, `FK`, `UK`), batasan `CHECK`, dan kardinalitas Crow's Foot sesuai `database/schema.sql`:

![Entity Relationship Diagram (ERD) — OmniStore OMS & Analytics Hub](erd.png)

- **Berkas gambar:** `docs/erd.png`
- **Berkas sumber:** `docs/erd.svg` (vektor) dan `docs/erd.mmd` (Mermaid `erDiagram`)

---

## Tahap 2: Generator Data Skala ≥ 1.000.000 Baris

### 2.1 Strategi Generator (`scripts/generate_data.py`)

Untuk memenuhi syarat minimum ≥ 1.000.000 baris dengan variasi data yang realistis, dibuat skrip Python deterministik (`seed = 42`) yang memadukan dataset mentah (`raw_dataset/`) dan data sintetis terdistribusi non-seragam, lalu memuatnya ke MySQL melalui `LOAD DATA LOCAL INFILE`:

1. **`customers` (25.000 baris):** Seluruh 25.000 baris dari `raw_dataset/customer_master.csv` dilengkapi nomor telepon sintetis terenkripsi **AES-256-CBC** pada kolom `phone_encrypted`.
2. **`products` (3.500 baris):** Memuat 1.175 produk awal dari `order_items.csv` lalu mensintesis hingga 3.500 baris dengan stok awal acak antara `500` sampai `5.000` agar stok tidak langsung habis saat uji beban JMeter.
3. **`orders` (350.000 baris) & `order_items` (1.050.000 baris):**
   - Menggabungkan 138.116 pesanan asli + 211.884 pesanan sintetis, serta 397.569 item asli + 652.431 item sintetis (`1 : 1..N`).
   - **Distribusi tidak seragam (Pareto & Musiman):** 20% produk terpopuler menyumbang **70,1%** transaksi item, jam pesanan ramai pada pukul `18.00–22.59` menyumbang **52,1%** transaksi sintetis, dan lonjakan musiman bulan November–Desember menyumbang **38,0%** transaksi sintetis.
   - Nilai `orders.total_amount` dihitung ulang dari akumulasi `SUM(order_items.net_sales)` agar konsisten 100%, sementara akun awal pada tabel `users` (`admin1`, `operator1`, `manager1`) tetap dipertahankan.

### 2.2 Waktu Eksekusi Generator

| Tahap Proses | Durasi |
| :--- | :---: |
| Pembuatan berkas CSV (`generated_*.csv`) | `19,38 detik` |
| Pemuatan massal ke MySQL (`LOAD DATA LOCAL INFILE` + `ANALYZE TABLE`) | `57,65 detik` |
| **Total Waktu Eksekusi** | **`77,03 detik` (`1,28 menit`)** |

### 2.3 Jumlah Baris & Integritas Data (`SELECT COUNT(*)`)

| Tabel | Jumlah Baris Eksak | Status Syarat Minimum |
| :--- | :---: | :--- |
| `customers` | `25.000` | Terpenuhi |
| `products` | `3.500` | Terpenuhi (≥ 3.000 master) |
| `orders` | `350.000` | Terpenuhi (≥ 5.000 transaksi lain) |
| `order_items` | **`1.050.000`** | **Terpenuhi (≥ 1.000.000 tabel besar)** |
| `users` | `3` | Akun default terjaga |
| `audit_logs` | `0` | Siap untuk pencatatan audit |

Hasil verifikasi integritas relasi dan konsistensi nominal:
- `orphan_orders_customer`: `0`
- `orphan_items_order`: `0`
- `orphan_items_product`: `0`
- `mismatched_order_totals`: `0`

### 2.4 Ukuran Tabel dan Indeks (`information_schema.TABLES`)

| Tabel | Estimasi `TABLE_ROWS` | Ukuran Data (`data_mb`) | Ukuran Indeks (`index_mb`) |
| :--- | :---: | :---: | :---: |
| `order_items` | `1.044.061` | `100,64 MB` | `94,23 MB` |
| `orders` | `374.742` | `46,61 MB` | `29,11 MB` |
| `customers` | `24.952` | `4,52 MB` | `0,00 MB` |
| `products` | `3.451` | `0,50 MB` | `0,00 MB` |
| `audit_logs` | `0` | `0,02 MB` | `0,02 MB` |
| `users` | `3` | `0,02 MB` | `0,02 MB` |
| **Total** | — | **`152,31 MB`** | **`123,38 MB`** |

> **Catatan:** Pada mesin penyimpanan `InnoDB`, kolom `TABLE_ROWS` di `information_schema.TABLES` merupakan nilai estimasi statistik untuk kecepatan pembacaan metadata, sedangkan jumlah baris eksak dibuktikan melalui `SELECT COUNT(*)` (`1.050.000` baris pada `order_items`).

---

## Tahap 5: Rencana Backup, Simulasi Bencana, dan Point-in-Time Recovery (PITR)

Seluruh pengujian backup, simulasi bencana, dan pemulihan dijalankan langsung pada basis data `omnistore_db` (MySQL 8.0.30 `InnoDB`) yang telah berisi **1.050.000 baris** pada tabel `order_items` dengan konfigurasi `log_bin=ON` dan `binlog_format=ROW`.

### 5.1 Rencana Backup, Target RPO/RTO, dan Aturan 3-2-1

Untuk menjaga keberlanjutan operasi transaksi *e-commerce* multi-kanal, ditetapkan target pemulihan berikut:

| Metrik | Target | Alasan Bisnis & Operasional |
| :--- | :---: | :--- |
| **RPO (*Recovery Point Objective*)** | **15 menit** | Pada jam sibuk (18.00–22.00 WIB), transaksi masuk secara kontinu. Batas kehilangan data maksimal 15 menit memastikan selisih pesanan yang belum tersalin ke arsip dapat ditangani tanpa mengganggu rekonsiliasi pembayaran dan stok gudang. |
| **RTO (*Recovery Time Objective*)** | **30 menit** | Waktu henti sistem di atas 30 menit menyebabkan antrean pesanan tertahan (*checkout timeout*) dan menurunkan kepercayaan pelanggan. Pemulihan penuh beserta *replay* transaksi terbaru harus selesai di bawah 30 menit. |

Rencana jadwal backup mingguan disusun mengikuti **Aturan 3-2-1** (**3** salinan data, pada **2** jenis media berbeda, dengan **1** salinan disimpan di luar lokasi/*off-site*):

| Hari / Frekuensi | Jenis Backup | Mode | Jadwal | Media & Lokasi Penyimpanan (3-2-1) |
| :--- | :--- | :---: | :---: | :--- |
| **Minggu** | **Full Backup** (`mysqldump --single-transaction`) | Hot | `02:00 WIB` | Lokal SSD (`backups/`), NAS/HDD eksternal, dan Cloud terenkripsi. |
| **Rabu** | **Differential / Snapshot Tengah Pekan** | Hot | `02:00 WIB` | Lokal SSD (`backups/`) dan disinkronkan ke NAS/HDD eksternal. |
| **Senin–Sabtu** | **Incremental (Arsip Binary Log)** | Hot | Tiap **15 menit** (`FLUSH BINARY LOGS` + salin binlog) & arsip harian `02:00 WIB` | Lokal SSD + salin otomatis ke NAS dan Cloud *object storage* (*off-site*). |

> **Alasan Pemilihan Mode Hot (`--single-transaction`):** Parameter `--single-transaction` memanfaatkan *MVCC snapshot* pada `InnoDB` sehingga seluruh tabel dicadangkan secara konsisten pada satu titik waktu tanpa mengunci tabel (*table lock*), dan aplikasi tetap dapat melayani transaksi tulis selama backup berjalan.

### 5.2 Uji Full Backup pada Skala 1 Juta Baris

Sebelum backup dimulai, posisi binary log dan format pencatatan diverifikasi melalui `SHOW MASTER STATUS;` (MySQL 8.0.30):
- **File binary log aktif:** `mysql-bin.000014`
- **Posisi awal:** `112384291`
- **Format binary log:** `ROW` (`log_bin = ON`)

Perintah full backup yang dijalankan:
```powershell
mysqldump -h 127.0.0.1 -P 3307 -u root -p --single-transaction --routines --triggers --source-data=2 --result-file="backups\full_backup.sql" omnistore_db
```

Hasil eksekusi aktual:
- **Berkas hasil:** `backups\full_backup.sql`
- **Ukuran berkas:** `139.795.843 bytes` (**`133,32 MB`**)
- **Durasi proses:** **`35,98 detik`** (`08:47:12` s.d. `08:47:48`)
- **Penanda posisi binlog di dalam berkas dump:** `-- CHANGE MASTER TO MASTER_LOG_FILE='mysql-bin.000014', MASTER_LOG_POS=112384291;` (cocok 100% dengan `SHOW MASTER STATUS;`).

### 5.3 Backup Perubahan via Binary Log & Simulasi Bencana

1. **Isolasi log transaksi pasca-backup (`FLUSH BINARY LOGS;`):** Log baru dibuka pada **`mysql-bin.000015`** agar perubahan setelah full backup terpisah bersih.
2. **Transaksi baru pasca-backup:** Ditambahkan **5 pesanan baru** (`ORD-PITR-001` s.d. `ORD-PITR-005`) beserta **5 baris** `order_items` pada pukul `08:52:29`–`08:52:30`.
3. **Pencatatan kondisi aman sebelum bencana (`waktu_aman = 2026-12-15 08:55:56`):**
   - `SHOW MASTER STATUS;`: File `mysql-bin.000015`, Position **`1607`**
   - Jumlah baris: `orders = 350.005`, `order_items = 1.050.005`
4. **Simulasi bencana (`waktu_bencana = 2026-12-15 08:58:03`):**
   - Dijalankan perintah perusak `DROP TABLE order_items;` (`1,13 sec`, tercatat di posisi `1836` pada `mysql-bin.000015`).
   - Verifikasi `SHOW TABLES;` menunjukkan tabel berkurang dari `6` menjadi **`5` tabel** (`order_items` hilang).
5. **Pengamanan file binary log:** Dijalankan `FLUSH BINARY LOGS;` dan berkas `mysql-bin.000015` (`1.883 bytes`) disalin ke `backups\mysql-bin.000015`.

### 5.4 Point-in-Time Recovery (PITR), Verifikasi `CHECKSUM TABLE`, & Analisis RTO

Pemulihan dilakukan dalam dua tahap: mengembalikan kondisi dasar dari `full_backup.sql`, lalu memutar ulang transaksi dari `mysql-bin.000015` hanya sampai posisi tepat sebelum bencana (`--stop-position=1607`).

1. **Restore Full Backup (`09:31:23` → `09:33:49`):**
   ```powershell
   mysql -h 127.0.0.1 -P 3307 -u root -p -e "SOURCE backups/full_backup.sql;" omnistore_db
   ```
   Durasi restore full backup: **`2 menit 26 detik`** (`146 detik`).
2. **Ekstrak & Replay Binary Log hingga Posisi Aman (`09:33:49` → `09:34:41`):**
   ```powershell
   mysqlbinlog --stop-position=1607 --result-file="backups\pitr_replay.sql" backups\mysql-bin.000015
   mysql -h 127.0.0.1 -P 3307 -u root -p -e "SOURCE backups/pitr_replay.sql;" omnistore_db
   ```
   *(Pada lingkungan Linux/Docker, perintah setara adalah `mysqlbinlog --stop-datetime="2026-12-15 08:56:00" backups/mysql-bin.000015 | mysql -u root -p omnistore_db`.)*  
   Durasi langkah ekstraksi dan replay (termasuk jeda input kredensial operator): **`52 detik`** (eksekusi SQL `pitr_replay.sql` sendiri selesai di bawah 1 detik).

#### Perbandingan Target vs Aktual RPO/RTO

| Parameter | Target Rencana | Hasil Uji Aktual | Status |
| :--- | :---: | :---: | :--- |
| **RTO (*Recovery Time Objective*)** | `30 menit` | **`3 menit 18 detik`** (`198 detik`: full restore `146s` + PITR `52s`) | **Terpenuhi** (lebih cepat `26 menit 42 detik`) |
| **RPO (*Recovery Point Objective*)** | `15 menit` | **`0 data hilang`** (seluruh 5 transaksi pasca-backup `ORD-PITR-001..005` pulih utuh) | **Terpenuhi** |

#### Bukti Integritas Data (`CHECKSUM TABLE` Sebelum vs Sesudah)

Setelah pemulihan, `SHOW TABLES;` kembali menampilkan **6 tabel**, `orders_pulih = 350.005`, `items_pulih = 1.050.005`, dan seluruh pesanan `ORD-PITR-001` s.d. `ORD-PITR-005` muncul utuh. Perbandingan `CHECKSUM TABLE` membuktikan data **100% identik** bit demi bit:

| Tabel | Checksum Sebelum Bencana (`08:55:56`) | Checksum Sesudah Pemulihan (`09:34:41`) | Status |
| :--- | :---: | :---: | :--- |
| `customers` | `2411505638` | `2411505638` | **Identik (100%)** |
| `products` | `1387800371` | `1387800371` | **Identik (100%)** |
| `orders` | `3387582326` | `3387582326` | **Identik (100%)** |
| `order_items` | `1863935455` | `1863935455` | **Identik (100%)** |

#### Analisis Faktor RTO & Upaya Optimasi di Skala Produksi
Meskipun RTO aktual (`3 menit 18 detik`) jauh di bawah target `30 menit` pada skala 1,05 juta baris (`~275,69 MB` data + indeks), metode *logical dump* (`mysqldump` + `SOURCE`) tetap memiliki batas skalabilitas: saat memulihkan data, MySQL harus membangun ulang indeks sekunder dan menulis ulang halaman `InnoDB`. Jika ukuran database tumbuh hingga puluhan gigabyte, waktu restore logis dapat melewati target RTO. Untuk menjaga RTO tetap di bawah 30 menit pada skala produksi, perbaikan yang direkomendasikan adalah:
1. Beralih ke *physical hot backup* (seperti **Percona XtraBackup** atau *disk snapshot*) yang menyalin berkas data biner langsung tanpa mem-parsing ulang jutaan baris `INSERT`.
2. Menggunakan utilitas *logical backup/restore* paralel (`mydumper` / `myloader`) jika tetap membutuhkan portabilitas SQL.
3. Menyesuaikan `innodb_buffer_pool_size` dan memperbesar `innodb_log_file_size` selama jendela pemulihan agar pembangunan indeks berjalan lebih cepat.

### 5.5 Skrip Backup Otomatis & Rotasi 7 Hari

Otomatisasi backup diimplementasikan dalam dua skrip yang setara di folder `scripts/`:
- **Windows (utama pada pengujian lokal):** `scripts/backup_rotate.ps1` (kompatibel **Windows PowerShell 5.1** dan **Windows Task Scheduler**).
- **Linux / Docker (pendamping lintas-platform):** `scripts/backup_rotate.sh` (kompatibel **cron**).

Alur kerja kedua skrip:
1. Membaca konfigurasi database dari `.env` dan meneruskan kata sandi hanya melalui variabel lingkungan proses (`MYSQL_PWD`) yang langsung dibersihkan setelah selesai.
2. Menjalankan `mysqldump --single-transaction --routines --triggers --source-data=2` ke berkas bertanda waktu `backups\omnistore_db_full_YYYYMMDD_HHMMSS.sql`.
3. Memverifikasi berkas hasil sukses dan berukuran `> 0` sebelum melakukan rotasi (jika gagal, berkas parsial dihapus dan backup lama dipertahankan).
4. Menghapus otomatis hanya berkas backup terjadwal (`omnistore_db_full_*.sql`) yang berumur **lebih dari 7 hari**, lalu mencatat ringkasan ke `backups\backup_rotate.log`.

#### Hasil Pengujian Aktual (`scripts/backup_rotate.ps1`)
Sebelum eksekusi, dibuat berkas uji berumur 10 hari (`omnistore_db_full_20261201_020000.sql`) untuk memverifikasi mekanisme rotasi. Saat dijalankan:
- **Berkas baru tercipta:** `omnistore_db_full_20261215_095839.sql` (`139.797.725 bytes` / **`133,32 MB`**) dalam **`2,55 detik`**.
- **Rotasi otomatis:** `omnistore_db_full_20261201_020000.sql` otomatis terhapus (`Rotated (deleted > 7 days)`), dengan ringkasan `deleted=1, remaining=1 (retention=7 days)`.

Contoh pendaftaran jadwal otomatis harian pukul `02:00`:
- **Windows Task Scheduler:**
  ```powershell
  schtasks /Create /TN "OmniStore_MySQL_Backup" /TR "powershell -NoProfile -ExecutionPolicy Bypass -File \"C:\Users\Kkris\Documents\SBD\tubes-sbd-kelompok13-ecommerce\scripts\backup_rotate.ps1\"" /SC DAILY /ST 02:00 /F
  ```
- **Linux Cron (`crontab -e`):**
  ```cron
  0 2 * * * /bin/bash /path/to/tubes-sbd-kelompok13-ecommerce/scripts/backup_rotate.sh
  ```

---

## Tahap 7: Dump Sampel Ringan (`docs/sample_dump_1000.sql`)

Untuk keperluan pemeriksaan cepat oleh dosen tanpa mengunggah berkas dump 1 juta baris ke GitHub/LMS, disediakan berkas sampel ringan **`docs/sample_dump_1000.sql`** (`137,25 KB` / `140.547 bytes`). Berkas ini mengekstrak irisan pesanan `ORD-1000001` s.d. `ORD-1000135` beserta seluruh baris induk yang berelasi sehingga integritas *Foreign Key* tetap terjaga 100% (`0` *orphan rows*):

| Tabel | Jumlah Baris Sampel | Keterangan |
| :--- | :---: | :--- |
| `customers` | `137` | Pelanggan unik dari pesanan sampel |
| `products` | `296` | Produk unik dari item pesanan sampel |
| `orders` | `137` | Rentang `ORD-1000001` s.d. `ORD-1000135` |
| `order_items` | `424` | Item detail pesanan sampel (`--hex-blob` aman UTF-8) |
| `users` | `3` | Akun default (`admin1`, `operator1`, `manager1`) |
| `audit_logs` | `0` | Struktur tabel (`--no-data`) |
| **Total** | **`997`** | Siap impor: `mysql -u root -p < docs/sample_dump_1000.sql` |

---

## Lampiran: Daftar Bukti Screenshot untuk Penyusunan PDF Akhir

Seluruh langkah di atas telah dilengkapi bukti tangkapan layar terminal (tanpa menampilkan kata sandi `.env`) untuk dilampirkan ke laporan PDF akhir kelompok:
1. **Bagian 1 (Tahap 1):** `SHOW VARIABLES` (`log_bin=ON`, `binlog_format=ROW`, `local_infile=ON`) & `SELECT COUNT(*)` data sampel (`50`, `30`, `100`, `250`).
2. **Bagian 2 (Tahap 1):** Diagram ERD Crow's Foot (`docs/erd.png`).
3. **Bagian 3 (Tahap 2):** Eksekusi `python scripts/generate_data.py` (`77,03 detik`), `SELECT COUNT(*)` (`1.050.000` baris `order_items`), `information_schema.TABLES`, dan pengecekan `0` *orphan rows*.
4. **Bagian 4 (Tahap 5):** `SHOW MASTER STATUS;` (`mysql-bin.000014`, pos `112384291`), eksekusi `mysqldump` ke `backups\full_backup.sql`, `Get-Item` (`133,32 MB`), dan penanda `MASTER_LOG_POS`.
5. **Bagian 5 (Tahap 5):** Kondisi `waktu_aman` (`08:55:56`, pos `1607`, `CHECKSUM TABLE` awal), simulasi bencana `DROP TABLE order_items;` (`08:58:03`, tinggal `5` tabel), penyalinan `mysql-bin.000015`, durasi pemulihan PITR (`09:31:23` → `09:34:41`, total `3 menit 18 detik`), dan verifikasi pulih (`6` tabel, `ORD-PITR-001..005`, `CHECKSUM TABLE` identik 100%).
6. **Bagian 6 (Tahap 5):** Pengujian `scripts\backup_rotate.ps1` beserta bukti rotasi otomatis berkas berumur > 7 hari (`deleted=1, remaining=1`).
