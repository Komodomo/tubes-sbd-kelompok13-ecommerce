# Laporan teknis tahap 1, 2, dan 5: OmniStore OMS & Analytics Hub

- Proyek: OmniStore OMS & Analytics Hub (Tugas Besar Sistem Basis Data, Kelompok 13)
- Repositori: `tubes-sbd-kelompok13-ecommerce`
- Penyusun: Kristian Gideon Lakaina (NIM 108072500032)
- Cakupan dokumen: Tahap 1 (studi kasus, normalisasi, dan desain ERD), Tahap 2 (generator data >= 1.000.000 baris), dan Tahap 5 (rencana backup, simulasi bencana, dan Point-in-Time Recovery)
- Lingkungan DBMS: MySQL 8.0 (`InnoDB`), `log_bin=ON`, `binlog_format=ROW`, `local_infile=ON`

> Catatan kontribusi tim: Rafi Mahendra menyusun skema basis data (`database/schema.sql`), data contoh awal (`database/seed_sample.sql`), dan konfigurasi MySQL (`mysql/my.cnf`) sebagai acuan bersama seluruh anggota tim.

---

## Tahap 1: Studi kasus, normalisasi skema, dan desain ERD

### 1.1 Deskripsi studi kasus dan domain operasional

OmniStore OMS & Analytics Hub menangani manajemen pesanan (*Order Management System*) dan analitik penjualan untuk toko daring multi-kanal. Kami mengembangkan sistem ini dari skema dasar *Group Assignment #1* agar sanggup menampung ratusan ribu pesanan dan jutaan baris item produk tanpa merusak integritas data.

OmniStore menerima pesanan dari empat kanal penjualan (`sales_channel`):
1. `Mobile App`
2. `Website`
3. `Social Media`
4. `Marketplace`

Pembeli datang dari banyak kota dan negara (`region`, `customer_country`, `customer_state`, `customer_city`). Gudang seperti `WH-003`, `WH-005`, `WH-010`, dan `WH-015` memproses pengiriman pesanan dengan pilihan metode bayar (`payment_method`) serta kurir (`shipping_method`) yang berbeda-beda. Sistem juga memantau stok barang saat transaksi masuk dan mencatat perubahan data sensitif untuk keperluan audit.

### 1.2 Pengguna sistem dan kebutuhan informasi utama

Berdasarkan tabel `users` dan pembagian peran aplikasi, ada tiga kelompok pengguna internal dengan kebutuhan data masing-masing:

| Peran (`role`) | Akun contoh | Tanggung jawab operasional | Informasi utama yang dibutuhkan |
| :--- | :--- | :--- | :--- |
| `admin` | `admin1` | Administrasi akun, pemeliharaan sistem, backup dan pemulihan database, serta pengawasan keamanan. | Daftar akun dan hak akses (`users`), catatan perubahan (`audit_logs`), kapasitas tabel, dan posisi binary log untuk backup atau PITR. |
| `operator` | `operator1` | Pengelolaan pesanan harian, pembaruan status pesanan (`Pending`, `Completed`, `Cancelled`, `Returned`), dan pengecekan stok barang. | Detail item per pesanan (`order_items`), ketersediaan `stock` pada `products`, alamat dan segmen pelanggan (`customers`), serta status bayar dan gudang pengirim. |
| `manager` | `manager1` | Pemantauan kinerja bisnis, evaluasi margin keuntungan, dan analisis tren penjualan lintas kanal. | Total pendapatan (`net_sales`, `total_amount`) dan `profit` per `sales_channel`, produk terlaris, tren tanggal (`order_date`), serta kontribusi segmen pelanggan (`Consumer`, `Premium`, `VIP`, `Business`). |

### 1.3 Alasan normalisasi skema (GA #1 3 tabel ke 6 tabel 3NF)

Pada rancangan lama *Group Assignment #1* (3 tabel) dan berkas mentah `raw_dataset/ecommerce_sales_customer_analytics_150k.csv`, atribut pelanggan terus diulang di setiap baris pesanan. Rafi menormalisasi skema itu menjadi enam tabel bentuk Normal Ketiga (3NF) di `database/schema.sql` supaya bebas anomali data.

Pemisahan pertama memindahkan kolom demografi pembeli (`customer_name`, `customer_age`, `gender`, `customer_segment`, `customer_city`, `customer_state`, `customer_country`, `region`, dan `customer_postal_code`) dari `orders` ke tabel master `customers`. Cara ini menghapus pengulangan data. Saat alamat pembeli berubah, aplikasi cukup mengubah satu baris di `customers` tanpa risiko *update anomaly*, dan data pembeli tetap aman meski pesanannya dihapus (*delete anomaly*).

Katalog barang (`product_name`, `product_category`, `product_subcategory`, `brand`, `supplier`, `unit_price`, `product_cost`, `product_rating`) juga dipisah ke tabel master `products`. Kolom `stock INT UNSIGNED NOT NULL DEFAULT 100` dengan `CONSTRAINT chk_products_stock CHECK (stock >= 0)` mencegah stok turun di bawah nol ketika banyak transaksi berjalan bersamaan.

Selanjutnya, header pesanan (`orders`) dipisah dari detail barangnya (`order_items`) dengan relasi `1 : 1..N` untuk memecah hubungan *Many-to-Many* antara `orders` dan `products`. Tabel `order_items` memakai *surrogate primary key* `order_item_id BIGINT UNSIGNED AUTO_INCREMENT` karena berkas mentah `raw_dataset/order_items.csv` punya pasangan `(order_id, product_id)` yang muncul lebih dari satu kali dalam pesanan yang sama. Aturan `CONSTRAINT chk_order_items_quantity CHECK (quantity > 0)` memastikan tidak ada item dengan jumlah nol atau negatif.

Untuk urusan tipe data dan privasi, semua angka uang memakai `DECIMAL` presisi tetap agar bebas dari galat pembulatan *floating-point*. Kolom berpilihan terbatas memakai `ENUM`, tanggal dan jam memakai `DATE`, `TIME`, dan `TIMESTAMP`, sementara nomor telepon pembeli disimpan di `phone_encrypted VARBINARY(255)` memakai enkripsi AES-256-CBC.

Terakhir, ada dua tabel pendukung yang sengaja tidak disambung dengan *Foreign Key* ke transaksi: `users` dan `audit_logs`. Tabel `users` menyimpan akun staf internal (`password_hash` bcrypt dan `UNIQUE username`) yang berbeda dari pembeli di `customers`, sehingga tidak berelasi ke `orders`. Tabel `audit_logs` mencatat aksi `INSERT`, `UPDATE`, dan `DELETE` lintas tabel bersama `old_data` dan `new_data` bertipe `JSON`, dengan pelaku `changed_by` diisi langsung oleh fungsi `CURRENT_USER()` MySQL. Tanpa FK keras, catatan audit tetap utuh meski akun staf atau data transaksinya dihapus. (Pada pengembangan backend tahap berikutnya, Rafi menambahkan satu tabel teknis `personal_access_tokens` di `database/schema.sql` untuk menyimpan token API Laravel Sanctum.)

### 1.4 Ringkasan 6 tabel, relasi, dan aturan integritas

| No | Tabel | Jenis | Primary key | Foreign key | Aturan integritas dan indeks utama |
| :-: | :--- | :--- | :--- | :--- | :--- |
| 1 | `customers` | Master | `customer_id` | - | `ENUM` pada `customer_segment`; `phone_encrypted` (`VARBINARY(255)`). |
| 2 | `products` | Master | `product_id` | - | `CHECK (stock >= 0)` mencegah stok negatif. |
| 3 | `orders` | Transaksi (header) | `order_id` | `customer_id` -> `customers` | `ON UPDATE CASCADE`, `ON DELETE RESTRICT`; komposit indeks `(order_status, sales_channel, order_date)` dan indeks `customer_id`. |
| 4 | `order_items` | Transaksi (detail) | `order_item_id` (AI) | `order_id` -> `orders`<br>`product_id` -> `products` | `CHECK (quantity > 0)`; `order_id` (`ON DELETE CASCADE`), `product_id` (`ON DELETE RESTRICT`). |
| 5 | `users` | Auth aplikasi | `user_id` (AI) | - | `UNIQUE (username)`; `role ENUM('admin','operator','manager')`. |
| 6 | `audit_logs` | Audit trail | `log_id` (AI) | - | Kolom `JSON` (`old_data`, `new_data`); indeks `(table_name, changed_at)`. |

### 1.5 Diagram ERD (notasi Crow's Foot)

Diagram di bawah menampilkan keenam tabel inti beserta atribut, kunci (`PK`, `FK`, `UK`), aturan `CHECK`, dan kardinalitas Crow's Foot sesuai `database/schema.sql`:

![Entity Relationship Diagram (ERD) OmniStore OMS & Analytics Hub](erd.png)

- Berkas gambar: `docs/erd.png`
- Berkas sumber: `docs/erd.svg` (vektor) dan `docs/erd.mmd` (Mermaid `erDiagram`)

---

## Tahap 2: Generator data skala >= 1.000.000 baris

### 2.1 Strategi generator (`scripts/generate_data.py`)

Saya menulis skrip Python deterministik (`seed = 42`) di `scripts/generate_data.py` untuk mengisi `omnistore_db` di atas satu juta baris. Skrip ini menggabungkan dataset mentah dari `raw_dataset/` dengan data sintetis ke berkas CSV sementara, lalu memuatnya lewat `LOAD DATA LOCAL INFILE`.

Pada tabel `customers`, seluruh 25.000 baris dari `raw_dataset/customer_master.csv` dimuat ulang dan diberi nomor telepon sintetis terenkripsi AES-256-CBC pada kolom `phone_encrypted`. Untuk `products`, skrip mengambil 1.175 produk awal dari `order_items.csv` lalu membuat produk sintetis hingga genap 3.500 baris. Stok awalnya diacak antara 500 sampai 5.000 unit supaya tidak cepat habis saat Dzaky menjalankan uji beban JMeter.

Untuk tabel transaksi, skrip menggabungkan 138.116 pesanan asli dengan 211.884 pesanan sintetis (total 350.000 baris `orders`), serta 397.569 item asli dengan 652.431 item sintetis (total 1.050.000 baris `order_items`). Sebarannya dibuat tidak seragam agar mendekati pola toko daring asli: 20% produk terpopuler menyumbang 70,1% transaksi item, jam ramai pukul 18.00 sampai 22.59 menyumbang 52,1% transaksi sintetis, dan bulan November sampai Desember menyumbang 38,0% transaksi sintetis. Kolom `orders.total_amount` dihitung ulang dari `SUM(order_items.net_sales)` supaya cocok 100%, sedangkan tiga akun bawaan di `users` (`admin1`, `operator1`, `manager1`) tetap dipertahankan.

### 2.2 Waktu eksekusi generator

| Tahap proses | Durasi |
| :--- | :---: |
| Pembuatan berkas CSV (`generated_*.csv`) | `19,38 detik` |
| Pemuatan massal ke MySQL (`LOAD DATA LOCAL INFILE` + `ANALYZE TABLE`) | `57,65 detik` |
| Total waktu eksekusi | `77,03 detik` (`1,28 menit`) |

### 2.3 Jumlah baris dan integritas data (`SELECT COUNT(*)`)

| Tabel | Jumlah baris eksak | Status syarat minimum |
| :--- | :---: | :--- |
| `customers` | `25.000` | Terpenuhi |
| `products` | `3.500` | Terpenuhi (>= 3.000 master) |
| `orders` | `350.000` | Terpenuhi (>= 5.000 transaksi lain) |
| `order_items` | `1.050.000` | Terpenuhi (>= 1.000.000 tabel besar) |
| `users` | `3` | Akun bawaan terjaga |
| `audit_logs` | `0` | Kosong, siap mencatat trigger audit |

Hasil pengecekan relasi dan kecocokan nominal:
- `orphan_orders_customer`: `0`
- `orphan_items_order`: `0`
- `orphan_items_product`: `0`
- `mismatched_order_totals`: `0`

### 2.4 Ukuran tabel dan indeks (`information_schema.TABLES`)

| Tabel | Estimasi `TABLE_ROWS` | Ukuran data (`data_mb`) | Ukuran indeks (`index_mb`) |
| :--- | :---: | :---: | :---: |
| `order_items` | `1.044.061` | `100,64 MB` | `94,23 MB` |
| `orders` | `374.742` | `46,61 MB` | `29,11 MB` |
| `customers` | `24.952` | `4,52 MB` | `0,00 MB` |
| `products` | `3.451` | `0,50 MB` | `0,00 MB` |
| `audit_logs` | `0` | `0,02 MB` | `0,02 MB` |
| `users` | `3` | `0,02 MB` | `0,02 MB` |
| Total | - | `152,31 MB` | `123,38 MB` |

> Catatan: Pada `InnoDB`, kolom `TABLE_ROWS` di `information_schema.TABLES` hanyalah angka perkiraan statistik untuk pembacaan metadata cepat. Jumlah baris pasti tetap dibuktikan lewat `SELECT COUNT(*)` yang menghasilkan `1.050.000` baris pada `order_items`.

---

## Tahap 5: Rencana backup, simulasi bencana, dan Point-in-Time Recovery (PITR)

Saya menjalankan seluruh pengujian backup, simulasi bencana, dan pemulihan langsung pada `omnistore_db` (MySQL 8.0.30 `InnoDB`) yang sudah berisi 1.050.000 baris `order_items`, dengan `log_bin=ON` dan `binlog_format=ROW`.

### 5.1 Rencana backup, target RPO/RTO, dan aturan 3-2-1

Untuk menjaga kelangsungan transaksi, ditetapkan dua target pemulihan berikut:

| Metrik | Target | Alasan bisnis dan operasional |
| :--- | :---: | :--- |
| RPO (*Recovery Point Objective*) | `15 menit` | Pada jam ramai (18.00 sampai 22.00 WIB), pesanan masuk terus-menerus. Batas kehilangan data maksimal 15 menit memudahkan tim mencocokkan selisih pembayaran dan stok gudang. |
| RTO (*Recovery Time Objective*) | `30 menit` | Gangguan lebih dari 30 menit menahan antrean checkout dan membuat pembeli batal bertransaksi. Restore penuh dan replay transaksi terbaru harus selesai di bawah 30 menit. |

Jadwal backup mingguan disusun mengikuti aturan 3-2-1 (3 salinan data, pada 2 jenis media berbeda, dengan 1 salinan di luar lokasi):

| Hari / frekuensi | Jenis backup | Mode | Jadwal | Media dan lokasi penyimpanan (3-2-1) |
| :--- | :--- | :---: | :---: | :--- |
| Minggu | Full backup (`mysqldump --single-transaction`) | Hot | `02:00 WIB` | SSD lokal (`backups/`), NAS/HDD eksternal, dan Cloud terenkripsi. |
| Rabu | Differential / snapshot tengah pekan | Hot | `02:00 WIB` | SSD lokal (`backups/`) dan disinkronkan ke NAS/HDD eksternal. |
| Senin sampai Sabtu | Incremental (arsip binary log) | Hot | Tiap 15 menit (`FLUSH BINARY LOGS` + salin binlog) dan arsip harian `02:00 WIB` | SSD lokal, lalu disalin ke NAS dan Cloud *object storage* (*off-site*). |

Sesuai panduan, ketiga lokasi itu disimulasikan di komputer lokal dengan tiga folder berbeda: `backups\salinan1_utama` (disk utama), `backups\salinan2_media_lain` (simulasi media lain), dan `backups\salinan3_offsite` (simulasi lokasi lain).

Saya memilih mode Hot dengan parameter `--single-transaction` karena `InnoDB` memanfaatkan *MVCC snapshot*. Seluruh tabel tetap terbaca konsisten pada satu titik waktu tanpa mengunci tabel, jadi aplikasi masih bisa menerima pesanan selama proses backup berjalan.

### 5.2 Uji full backup pada skala 1 juta baris

Sebelum backup dimulai, posisi binary log dan format pencatatannya dicek lewat `SHOW MASTER STATUS;` di MySQL 8.0.30:
- File binary log aktif: `mysql-bin.000014`
- Posisi awal: `112384291`
- Format binary log: `ROW` (`log_bin = ON`)

Perintah full backup yang dijalankan di PowerShell:
```powershell
mysqldump -h 127.0.0.1 -P 3307 -u root -p --single-transaction --routines --triggers --source-data=2 --result-file="backups\full_backup.sql" omnistore_db
```

Hasil eksekusi aktual:
- Berkas hasil: `backups\full_backup.sql`
- Ukuran berkas: `139.795.843 bytes` (`133,32 MB`)
- Rentang waktu pengerjaan manual: `35,98 detik` (`08:47:12` sampai `08:47:48`), dihitung dari selisih `CreationTime` dan `LastWriteTime` berkas. Angka ini mencakup percobaan pertama yang gagal karena salah kata sandi, pengetikan ulang kata sandi, dan proses dump.
- Durasi dump tanpa jeda pengetikan: `2,55 detik` untuk data yang sama (`133,32 MB`), diukur otomatis oleh `scripts/backup_rotate.ps1` pada hari yang sama (lihat bagian 5.5).
- Penanda posisi binlog di dalam berkas dump: `-- CHANGE MASTER TO MASTER_LOG_FILE='mysql-bin.000014', MASTER_LOG_POS=112384291;` (cocok 100% dengan `SHOW MASTER STATUS;`).

### 5.3 Backup perubahan via binary log dan simulasi bencana

Pertama, saya menjalankan `FLUSH BINARY LOGS;` agar transaksi baru setelah full backup masuk ke berkas log terpisah, yaitu `mysql-bin.000015`. Pada pukul `08:52:29` sampai `08:52:30`, saya memasukkan lima pesanan baru (`ORD-PITR-001` sampai `ORD-PITR-005`) beserta lima baris `order_items`.

Tepat sebelum simulasi bencana (`waktu_aman = 2026-12-15 08:55:56`), posisi aman tercatat di `mysql-bin.000015` posisi `1607`, dengan jumlah `orders = 350.005` dan `order_items = 1.050.005`. Nilai `CHECKSUM TABLE` keempat tabel utama juga dicatat sebagai pembanding.

Simulasi bencana dilakukan pada pukul `08:58:03` dengan menjalankan `DROP TABLE order_items;` (`1,13 sec`, tercatat di posisi `1836` pada `mysql-bin.000015`). Saat dicek dengan `SHOW TABLES;`, daftar tabel menyusut dari 6 menjadi 5 tabel karena `order_items` hilang. Setelah itu saya menjalankan `FLUSH BINARY LOGS;` lagi dan menyalin `mysql-bin.000015` (`1.883 bytes`) ke `backups\mysql-bin.000015`.

### 5.4 Point-in-Time Recovery (PITR), verifikasi `CHECKSUM TABLE`, dan analisis RTO

Pemulihan berjalan dalam dua langkah: mengembalikan kondisi dasar dari `full_backup.sql`, lalu memutar ulang transaksi dari `mysql-bin.000015` hanya sampai posisi aman sebelum bencana (`--stop-position=1607`).

1. Restore full backup (`09:31:23` ke `09:33:49`, durasi `2 menit 26 detik` atau `146 detik`):
   ```powershell
   mysql -h 127.0.0.1 -P 3307 -u root -p -e "SOURCE backups/full_backup.sql;" omnistore_db
   ```
2. Ekstrak dan replay binary log hingga posisi aman (`09:33:49` ke `09:34:41`, durasi `52 detik` termasuk jeda input password; eksekusi `pitr_replay.sql` sendiri di bawah 1 detik):
   ```powershell
   mysqlbinlog --stop-position=1607 --result-file="backups\pitr_replay.sql" backups\mysql-bin.000015
   mysql -h 127.0.0.1 -P 3307 -u root -p -e "SOURCE backups/pitr_replay.sql;" omnistore_db
   ```
   (Di lingkungan Linux atau Docker, perintah yang setara adalah `mysqlbinlog --stop-datetime="2026-12-15 08:56:00" backups/mysql-bin.000015 | mysql -u root -p omnistore_db`.)

#### Perbandingan target vs aktual RPO/RTO

| Parameter | Target rencana | Hasil uji aktual | Status |
| :--- | :---: | :---: | :--- |
| RTO (*Recovery Time Objective*) | `30 menit` | `3 menit 18 detik` (`198 detik`: full restore `146s` + PITR `52s`) | Terpenuhi (lebih cepat `26 menit 42 detik`) |
| RPO (*Recovery Point Objective*) | `15 menit` | `0 data hilang` (kelima transaksi `ORD-PITR-001` sampai `ORD-PITR-005` pulih utuh) | Terpenuhi |

#### Bukti integritas data (`CHECKSUM TABLE` sebelum vs sesudah)

Setelah pemulihan, `SHOW TABLES;` kembali menampilkan 6 tabel, `orders_pulih = 350.005`, `items_pulih = 1.050.005`, dan kelima pesanan `ORD-PITR-001` sampai `ORD-PITR-005` kembali utuh. Perbandingan `CHECKSUM TABLE` berikut membuktikan data pulih 100% sama bit demi bit:

| Tabel | Checksum sebelum bencana (`08:55:56`) | Checksum sesudah pemulihan (`09:34:41`) | Status |
| :--- | :---: | :---: | :--- |
| `customers` | `2411505638` | `2411505638` | Identik (100%) |
| `products` | `1387800371` | `1387800371` | Identik (100%) |
| `orders` | `3387582326` | `3387582326` | Identik (100%) |
| `order_items` | `1863935455` | `1863935455` | Identik (100%) |

#### Analisis faktor RTO di skala produksi

Pada ukuran data `275,69 MB` (1,05 juta baris `order_items`), metode dump logis (`mysqldump` + `SOURCE`) selesai dalam `3 menit 18 detik`, jauh di bawah batas `30 menit`. Meski begitu, restore logis akan melambat jika ukuran basis data tumbuh hingga puluhan gigabyte karena MySQL harus membaca jutaan baris `INSERT` dan membangun ulang indeks sekunder dari awal. Untuk menjaga RTO tetap di bawah 30 menit pada skala besar, tim perlu memakai *physical hot backup* seperti Percona XtraBackup atau *disk snapshot* agar berkas data biner tersalin langsung. Jika tetap butuh format SQL, utilitas paralel seperti `mydumper`/`myloader` bersama penyesuaian `innodb_buffer_pool_size` dan `innodb_log_file_size` bisa mempercepat pemulihan.

### 5.5 Skrip backup otomatis dan rotasi 7 hari

Otomatisasi backup tersedia dalam dua skrip di folder `scripts/`: `scripts/backup_rotate.ps1` untuk Windows PowerShell 5.1 (Task Scheduler), dan `scripts/backup_rotate.sh` untuk Linux/Docker (cron).

Kedua skrip membaca konfigurasi dari `.env` lalu mengirim kata sandi hanya lewat variabel lingkungan proses `MYSQL_PWD` yang langsung dihapus setelah dump selesai. Skrip menjalankan `mysqldump --single-transaction --routines --triggers --source-data=2` ke berkas bertanda waktu `backups\salinan1_utama\omnistore_db_full_YYYYMMDD_HHMMSS.sql`, lalu menyalinnya ke `backups\salinan2_media_lain` dan `backups\salinan3_offsite`. Isi tiap salinan dicocokkan dengan berkas asal (SHA256 di PowerShell, `cmp` di Bash). Jika dump dan kedua salinan sukses, skrip baru menghapus berkas backup terjadwal (`omnistore_db_full_*.sql`) yang berumur lebih dari 7 hari di ketiga folder lalu mencatat ringkasannya ke `backups\backup_rotate.log`.

#### Hasil pengujian aktual (`scripts/backup_rotate.ps1`)

Pengujian pertama (15 Desember 2026) memakai versi awal skrip yang masih menyimpan ke satu folder. Sebelum menjalankan skrip, saya membuat satu berkas uji bertanggal 10 hari lalu (`omnistore_db_full_20261201_020000.sql`) untuk menguji rotasi. Saat dijalankan, skrip membuat `omnistore_db_full_20261215_095839.sql` (`139.797.725 bytes` atau `133,32 MB`) dalam `2,55 detik`, lalu menghapus `omnistore_db_full_20261201_020000.sql` otomatis dengan ringkasan `deleted=1, remaining=1 (retention=7 days)`.

Pengujian kedua (23 Desember 2026) memakai versi tiga salinan, dengan satu berkas uji bertanggal 10 hari lalu di tiap folder. Skrip membuat `omnistore_db_full_20261223_164830.sql` (`133,32 MB`) dalam `1,91 detik`, menyalinnya ke dua folder lain dengan hasil `SHA256 match`, lalu menghapus berkas lama di ketiga folder (`deleted=1, remaining=1` per folder). Saat salinan ketiga sengaja digagalkan, skrip berhenti dengan `exit 1` dan tidak menghapus backup lama.

Contoh pendaftaran jadwal otomatis harian pukul `02:00`:
- Windows Task Scheduler:
  ```powershell
  schtasks /Create /TN "OmniStore_MySQL_Backup" /TR "powershell -NoProfile -ExecutionPolicy Bypass -File \"C:\Users\Kkris\Documents\SBD\tubes-sbd-kelompok13-ecommerce\scripts\backup_rotate.ps1\"" /SC DAILY /ST 02:00 /F
  ```
- Linux Cron (`crontab -e`):
  ```cron
  0 2 * * * /bin/bash /path/to/tubes-sbd-kelompok13-ecommerce/scripts/backup_rotate.sh
  ```

---

## Tahap 7: Dump sampel ringan (`docs/sample_dump_1000.sql`)

Untuk memudahkan dosen memeriksa contoh data tanpa mengunggah dump 1 juta baris ke GitHub atau LMS, saya membuat berkas sampel `docs/sample_dump_1000.sql` berukuran `137,25 KB` (`140.547 bytes`). Berkas ini mengambil irisan pesanan `ORD-1000001` sampai `ORD-1000135` beserta seluruh baris induknya sehingga relasi *Foreign Key* tetap valid 100% (`0` *orphan rows*):

| Tabel | Jumlah baris sampel | Keterangan |
| :--- | :---: | :--- |
| `customers` | `137` | Pelanggan unik dari pesanan sampel |
| `products` | `296` | Produk unik dari item pesanan sampel |
| `orders` | `137` | Rentang `ORD-1000001` sampai `ORD-1000135` |
| `order_items` | `424` | Item detail pesanan sampel (`--hex-blob` aman UTF-8) |
| `users` | `3` | Akun bawaan (`admin1`, `operator1`, `manager1`) |
| `audit_logs` | `0` | Struktur tabel saja (`--no-data`) |
| Total | `997` | Cara impor: `mysql -u root -p < docs/sample_dump_1000.sql` |

---

## Lampiran: Daftar bukti screenshot untuk laporan PDF akhir

Tangkapan layar terminal berikut (tanpa menampilkan kata sandi `.env`) disiapkan untuk dilampirkan ke laporan PDF kelompok. Gambar bertanda (*) diambil pada 23 Desember 2026 dari basis data yang sama setelah pemulihan. Tangkapan layar lainnya diambil saat pengerjaan pada 15 Desember 2026.

**Tahap 1 (`docs/Bukti_Tahap1/`)**
1. `1_ERD_Crows_Foot.png`: diagram ERD Crow's Foot (salinan `docs/erd.png`).
2. `2_Struktur_Tabel_dan_Constraint.png` (*): daftar 6 tabel, `PRIMARY KEY`, `FOREIGN KEY`, `UNIQUE`, `CHECK`, dan kolom acuan tiap *foreign key*.

**Tahap 2 (`scripts/Bukti_Tahap2/`)**
1. `1_Generator_1_Juta_Baris_dan_Verifikasi.png`: eksekusi `python scripts/generate_data.py` (`77,03 detik`), jumlah baris tiap tabel (`1.050.000` baris `order_items`), ukuran tabel dari `information_schema.TABLES`, dan pengecekan `0` *orphan rows*.

**Tahap 5 (`scripts/Bukti_Tahap5/`)**
1. `1_Konfigurasi_Binary_Log.png` (*): `log_bin=ON`, `binlog_format=ROW`, `local_infile=ON`, versi `8.0.30`.
2. `2_Posisi_Binlog_Sebelum_Backup.png`: `SHOW MASTER STATUS;` (`mysql-bin.000014`, posisi `112384291`).
3. `3_Full_Backup_mysqldump.png`: eksekusi `mysqldump`, ukuran berkas (`139.795.843 bytes`), dan penanda `MASTER_LOG_POS`.
4. `4_Transaksi_Baru_Setelah_Backup.png` (*): lima pesanan `ORD-PITR-001` sampai `ORD-PITR-005` beserta itemnya (`created_at` pukul `08:52:29`).
5. `5_Transaksi_Baru_di_Binlog.png` (*): kelima transaksi yang sama di dalam `mysql-bin.000015`.
6. `6_Kondisi_Sebelum_Bencana_Checksum.png`: `waktu_aman` (`08:55:56`, posisi `1607`), jumlah baris, dan `CHECKSUM TABLE` awal.
7. `7_Simulasi_Bencana_DROP_TABLE.png`: `DROP TABLE order_items;` (`08:58:03`, tinggal 5 tabel).
8. `8_Salin_Binlog.png`: penyalinan `mysql-bin.000015` ke `backups\`.
9. `9_Posisi_DROP_di_Binlog.png` (*): `SHOW BINLOG EVENTS`, dengan `DROP TABLE` tercatat setelah posisi aman `1607`.
10. `10_Recovery_Restore_dan_PITR.png`: restore dan replay binlog (`09:31:23` ke `09:34:41`, total `3 menit 18 detik`).
11. `11_Verifikasi_Setelah_Recovery_Checksum.png`: 6 tabel kembali, lima pesanan uji pulih, dan `CHECKSUM TABLE` identik 100%.
12. `12_Skrip_Backup_Otomatis_dan_Rotasi.png`: uji skrip versi awal dengan rotasi (`deleted=1, remaining=1`).
13. `13_Backup_Otomatis_ke_3_Folder_Salinan.png` (*): uji skrip versi tiga salinan, pencocokan SHA256, dan rotasi di tiap folder.
14. `14_Durasi_Full_Backup.png` (*): waktu dibuat dan selesai `full_backup.sql` (selisih `35,98 detik`) serta durasi dump otomatis dari `backup_rotate.log`.
