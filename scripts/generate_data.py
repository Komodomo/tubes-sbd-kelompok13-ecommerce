#!/usr/bin/env python3
"""
OmniStore OMS & Analytics Hub — Realistic >= 1,000,000-Row Data Generator (Tahap 2)

Generates deterministic, Pareto/seasonal-weighted CSV datasets in raw_dataset/
and bulk-loads them into MySQL 8.0 (omnistore_db) via LOAD DATA LOCAL INFILE:
  - customers   :    25,000 rows (with AES-256-CBC encrypted phone numbers)
  - products    :     3,500 rows (stock 500..5000)
  - orders      :   350,000 rows (138,116 raw + 211,884 synthetic)
  - order_items : 1,050,000 rows (397,569 raw + 652,431 synthetic; Pareto 20/70)
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import os
import shutil
import socket
import subprocess
import sys
import time
from collections import defaultdict
from datetime import date, timedelta
from pathlib import Path

import numpy as np
from cryptography.hazmat.primitives import padding as sym_padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

TARGET_CUSTOMERS = 25_000
TARGET_PRODUCTS = 3_500
TARGET_ORDERS = 350_000
TARGET_ORDER_ITEMS = 1_050_000

CATEGORIES = [
    ("Electronics", ["Smartphones", "Laptops", "Audio", "Wearables", "Cameras"]),
    ("Home & Kitchen", ["Appliances", "Cookware", "Furniture", "Lighting", "Storage"]),
    ("Fashion", ["Apparel", "Footwear", "Watches", "Bags", "Accessories"]),
    ("Beauty & Health", ["Skincare", "Fragrance", "Supplements", "Haircare", "Grooming"]),
    ("Sports & Outdoors", ["Fitness", "Cycling", "Camping", "Running", "Team Sports"]),
]
BRANDS = [
    "Apple", "Samsung", "Sony", "LG", "Nike", "Adidas", "Philips",
    "Dyson", "Logitech", "Anker", "Xiaomi", "Bosch", "Asics", "Puma",
]
SUPPLIERS = [
    "Alibaba", "Amazon Supply", "Euro Logistics", "Asian Manufacturing",
    "Global Trade Co", "Pacific Distributors", "Prime Wholesale",
]
ADJECTIVES = [
    "Pro", "Ultra", "Smart", "Compact", "Eco", "Studio", "Prime",
    "Essential", "Dynamic", "Aero", "Classic", "NextGen", "Elite",
]
ORDER_STATUSES = np.array(["Completed", "Pending", "Cancelled", "Returned"])
ORDER_STATUS_P = np.array([0.72, 0.14, 0.09, 0.05])
SALES_CHANNELS = np.array(["Mobile App", "Website", "Social Media", "Marketplace"])
SALES_CHANNEL_P = np.array([0.36, 0.34, 0.14, 0.16])
PAYMENT_METHODS = np.array([
    "Credit Card", "Debit Card", "Digital Wallet", "PayPal",
    "Bank Transfer", "Cash on Delivery", "Buy Now Pay Later",
])
PAYMENT_METHOD_P = np.array([0.28, 0.20, 0.22, 0.10, 0.08, 0.07, 0.05])
CURRENCIES = np.array(["USD", "EUR", "GBP", "CAD", "AUD", "AED", "INR"])
CURRENCY_P = np.array([0.52, 0.16, 0.10, 0.06, 0.06, 0.05, 0.05])
SHIPPING_METHODS = np.array(["Standard", "Express", "Economy", "Same Day"])
SHIPPING_METHOD_P = np.array([0.48, 0.26, 0.18, 0.08])
WAREHOUSES = np.array([f"WH-{i:03d}" for i in range(1, 20)])


def load_env(env_path: Path) -> dict[str, str]:
    env: dict[str, str] = {}
    if not env_path.exists():
        return env
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        val = val.strip().strip('"').strip("'")
        env[key.strip()] = val
    return env


def tcp_open(host: str, port: int, timeout: float = 0.6) -> bool:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True
    except OSError:
        return False


def detect_port(host: str, env: dict[str, str]) -> int:
    if tcp_open(host, 3307):
        return 3307
    if "MYSQL_PORT" in env and env["MYSQL_PORT"].isdigit():
        return int(env["MYSQL_PORT"])
    return 3306


def detect_mysql_bin(explicit: str | None) -> str:
    if explicit:
        return explicit
    laragon_mysql = Path(r"C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysql.exe")
    if laragon_mysql.exists():
        return str(laragon_mysql)
    which_mysql = shutil.which("mysql")
    if which_mysql:
        return which_mysql
    raise FileNotFoundError("mysql client binary not found. Pass --mysql-bin explicitly.")


def encrypt_phone_hex(phone: str, aes_key: bytes, iv: bytes) -> str:
    padder = sym_padding.PKCS7(128).padder()
    padded = padder.update(phone.encode("utf-8")) + padder.finalize()
    cipher = Cipher(algorithms.AES(aes_key), modes.CBC(iv))
    encryptor = cipher.encryptor()
    ct = encryptor.update(padded) + encryptor.finalize()
    return (iv + ct).hex().upper()


def generate_customers(
    raw_dir: Path, rng: np.random.Generator, aes_secret: str
) -> list[str]:
    src = raw_dir / "customer_master.csv"
    dst = raw_dir / "generated_customers.csv"
    aes_key = hashlib.sha256(aes_secret.encode("utf-8")).digest()

    customer_ids: list[str] = []
    start_ts = int(time.mktime((2020, 1, 1, 0, 0, 0, 0, 0, 0)))
    span_sec = 4 * 365 * 86400

    with src.open("r", encoding="utf-8", newline="") as fin, dst.open(
        "w", encoding="utf-8", newline=""
    ) as fout:
        reader = csv.DictReader(fin)
        writer = csv.writer(fout, lineterminator="\n")
        rows = list(reader)
        if len(rows) != TARGET_CUSTOMERS:
            raise ValueError(f"Expected {TARGET_CUSTOMERS} customers, got {len(rows)}")

        ivs = rng.bytes(len(rows) * 16)
        area_codes = rng.integers(200, 999, size=len(rows))
        prefixes = rng.integers(200, 999, size=len(rows))
        lines = rng.integers(1000, 9999, size=len(rows))
        offsets = rng.integers(0, span_sec, size=len(rows))

        for i, row in enumerate(rows):
            cid = row["customer_id"]
            customer_ids.append(cid)
            phone = f"+1-{area_codes[i]}-{prefixes[i]}-{lines[i]}"
            iv = ivs[i * 16 : (i + 1) * 16]
            phone_hex = encrypt_phone_hex(phone, aes_key, iv)
            created_at = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(start_ts + int(offsets[i])))
            writer.writerow([
                cid,
                row["customer_name"],
                row["customer_age"],
                row["gender"],
                row["customer_segment"],
                row["customer_city"],
                row["customer_state"],
                row["customer_country"],
                row["region"],
                row["customer_postal_code"],
                row["customer_acquisition_cost"],
                phone_hex,
                created_at,
            ])

    return customer_ids


def generate_products(
    raw_dir: Path, rng: np.random.Generator
) -> tuple[list[str], np.ndarray, np.ndarray]:
    catalog_src = raw_dir / "product_catalog.csv"
    items_src = raw_dir / "order_items.csv"
    dst = raw_dir / "generated_products.csv"

    observed_prices: dict[str, tuple[float, float]] = {}
    if catalog_src.exists():
        with catalog_src.open("r", encoding="utf-8", newline="") as f:
            for r in csv.DictReader(f):
                observed_prices[r["product_id"]] = (float(r["unit_price"]), float(r["product_cost"]))

    with items_src.open("r", encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            pid = r["product_id"]
            if pid not in observed_prices:
                qty = max(1, int(float(r["quantity"])))
                up = float(r["unit_price"])
                pc = float(r["product_cost"]) / qty
                observed_prices[pid] = (round(up, 2), round(max(1.0, pc), 2))

    catalog_rows: dict[str, dict[str, str]] = {}
    if catalog_src.exists():
        with catalog_src.open("r", encoding="utf-8", newline="") as f:
            for r in csv.DictReader(f):
                catalog_rows[r["product_id"]] = r

    prod_ids: list[str] = []
    unit_prices = np.empty(TARGET_PRODUCTS, dtype=np.float64)
    unit_costs = np.empty(TARGET_PRODUCTS, dtype=np.float64)
    stocks = rng.integers(500, 5001, size=TARGET_PRODUCTS)
    ratings = np.round(rng.uniform(2.8, 5.0, size=TARGET_PRODUCTS), 1)
    start_ts = int(time.mktime((2020, 1, 1, 8, 0, 0, 0, 0, 0)))
    offsets = rng.integers(0, 3 * 365 * 86400, size=TARGET_PRODUCTS)

    with dst.open("w", encoding="utf-8", newline="") as fout:
        writer = csv.writer(fout, lineterminator="\n")
        for idx in range(TARGET_PRODUCTS):
            pid = f"PROD-{idx + 1:06d}"
            prod_ids.append(pid)
            if pid in catalog_rows:
                cr = catalog_rows[pid]
                name = cr["product_name"]
                cat = cr["product_category"]
                subcat = cr["product_subcategory"]
                brand = cr["brand"]
                supplier = cr["supplier"]
                up = float(cr["unit_price"])
                pc = float(cr["product_cost"])
                rating = cr["product_rating"]
            else:
                cat, subcats = CATEGORIES[idx % len(CATEGORIES)]
                subcat = subcats[(idx // len(CATEGORIES)) % len(subcats)]
                brand = BRANDS[idx % len(BRANDS)]
                supplier = SUPPLIERS[idx % len(SUPPLIERS)]
                adj = ADJECTIVES[(idx * 7) % len(ADJECTIVES)]
                name = f"{brand} {adj} {subcat} Series-{idx + 1}"
                if pid in observed_prices:
                    up, pc = observed_prices[pid]
                else:
                    up = round(float(rng.uniform(14.99, 1299.99)), 2)
                    pc = round(up * float(rng.uniform(0.45, 0.76)), 2)
                rating = f"{ratings[idx]:.1f}"

            unit_prices[idx] = up
            unit_costs[idx] = pc
            created_at = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(start_ts + int(offsets[idx])))
            writer.writerow([
                pid, name, cat, subcat, brand, supplier,
                f"{up:.2f}", f"{pc:.2f}", int(stocks[idx]), rating, created_at,
            ])

    return prod_ids, unit_prices, unit_costs


def build_pareto_product_weights(n_products: int) -> np.ndarray:
    """Top 20% products receive 70% of selection probability (Zipf-weighted inside)."""
    top_k = int(n_products * 0.20)
    ranks_top = np.arange(1, top_k + 1, dtype=np.float64)
    w_top = 1.0 / np.power(ranks_top, 0.75)
    w_top = (w_top / w_top.sum()) * 0.70

    ranks_rest = np.arange(1, n_products - top_k + 1, dtype=np.float64)
    w_rest = 1.0 / np.power(ranks_rest, 0.50)
    w_rest = (w_rest / w_rest.sum()) * 0.30

    weights = np.concatenate([w_top, w_rest])
    return weights / weights.sum()


def build_date_pool(rng: np.random.Generator, count: int) -> list[str]:
    """2022-01-01..2025-12-31 with ~38% concentrated in Nov-Dec seasonal peak."""
    start = date(2022, 1, 1)
    total_days = (date(2025, 12, 31) - start).days + 1
    all_dates = [start + timedelta(days=d) for d in range(total_days)]
    peak_dates = [d.isoformat() for d in all_dates if d.month in (11, 12)]
    off_dates = [d.isoformat() for d in all_dates if d.month not in (11, 12)]

    is_peak = rng.random(count) < 0.38
    peak_idx = rng.integers(0, len(peak_dates), size=count)
    off_idx = rng.integers(0, len(off_dates), size=count)
    return [
        peak_dates[peak_idx[i]] if is_peak[i] else off_dates[off_idx[i]]
        for i in range(count)
    ]


def build_time_pool(rng: np.random.Generator, count: int) -> list[str]:
    """~52% of orders placed during evening peak hours 18:00-22:59."""
    is_peak = rng.random(count) < 0.52
    peak_hours = rng.integers(18, 23, size=count)
    off_choices = np.array([h for h in range(24) if h < 18 or h == 23])
    off_hours = off_choices[rng.integers(0, len(off_choices), size=count)]
    mins = rng.integers(0, 60, size=count)
    secs = rng.integers(0, 60, size=count)
    return [
        f"{(peak_hours[i] if is_peak[i] else off_hours[i]):02d}:{mins[i]:02d}:{secs[i]:02d}"
        for i in range(count)
    ]


def generate_orders_and_items(
    raw_dir: Path,
    rng: np.random.Generator,
    customer_ids: list[str],
    prod_ids: list[str],
    prod_prices: np.ndarray,
    prod_costs: np.ndarray,
) -> dict[str, float]:
    orders_src = raw_dir / "ecommerce_sales_customer_analytics_150k.csv"
    items_src = raw_dir / "order_items.csv"
    orders_dst = raw_dir / "generated_orders.csv"
    items_dst = raw_dir / "generated_order_items.csv"

    order_totals_cents: dict[str, int] = defaultdict(int)

    # 1. Read raw orders
    raw_orders: list[tuple[str, ...]] = []
    with orders_src.open("r", encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            raw_orders.append((
                r["order_id"],
                r["customer_id"],
                r["order_date"],
                r["order_time"],
                r["order_status"],
                r["sales_channel"],
                r["payment_method"],
                r["payment_status"],
                r["currency"],
                r["shipping_method"],
                r["warehouse"],
                f"{r['order_date']} {r['order_time']}",
            ))

    n_raw_orders = len(raw_orders)
    n_syn_orders = TARGET_ORDERS - n_raw_orders
    if n_syn_orders <= 0:
        raise ValueError("TARGET_ORDERS must exceed raw orders count.")

    # 2. Write order_items (raw + synthetic) while accumulating order_totals_cents
    n_raw_items = 0
    with items_dst.open("w", encoding="utf-8", newline="") as fout:
        writer = csv.writer(fout, lineterminator="\n")
        with items_src.open("r", encoding="utf-8", newline="") as fin:
            for r in csv.DictReader(fin):
                n_raw_items += 1
                oid = r["order_id"]
                ns = float(r["net_sales"])
                order_totals_cents[oid] += int(round(ns * 100))
                writer.writerow([
                    oid,
                    r["product_id"],
                    int(float(r["quantity"])),
                    f"{float(r['unit_price']):.2f}",
                    f"{float(r['discount_amount']):.2f}",
                    f"{float(r['tax_amount']):.2f}",
                    f"{float(r['shipping_cost']):.2f}",
                    f"{ns:.2f}",
                    f"{float(r['profit']):.2f}",
                ])

        n_syn_items = TARGET_ORDER_ITEMS - n_raw_items
        if n_syn_items < n_syn_orders:
            raise ValueError("Synthetic items must be >= synthetic orders for 1:1..N.")

        # Guarantee at least 1 item per synthetic order, then distribute remainder
        base_order_idx = np.arange(n_syn_orders, dtype=np.int32)
        extra_order_idx = rng.integers(0, n_syn_orders, size=n_syn_items - n_syn_orders, dtype=np.int32)
        all_order_idx = np.concatenate([base_order_idx, extra_order_idx])
        rng.shuffle(all_order_idx)

        p_weights = build_pareto_product_weights(len(prod_ids))
        prod_idx = rng.choice(len(prod_ids), size=n_syn_items, p=p_weights)
        quantities = rng.choice([1, 2, 3, 4, 5], size=n_syn_items, p=[0.44, 0.27, 0.15, 0.09, 0.05])
        disc_rates = np.where(rng.random(n_syn_items) < 0.55, rng.uniform(0.05, 0.35, size=n_syn_items), 0.0)
        tax_rates = rng.uniform(0.05, 0.12, size=n_syn_items)
        ship_costs = np.round(np.where(rng.random(n_syn_items) < 0.70, rng.uniform(3.0, 25.0, size=n_syn_items), 0.0), 2)

        ups = prod_prices[prod_idx]
        pcs = prod_costs[prod_idx]
        gross = np.round(ups * quantities, 2)
        discounts = np.round(gross * disc_rates, 2)
        taxable = gross - discounts
        taxes = np.round(taxable * tax_rates, 2)
        net_sales = np.round(taxable + taxes + ship_costs, 2)
        profits = np.round(taxable - (pcs * quantities), 2)

        # Accumulate synthetic order totals in integer cents
        net_cents = np.rint(net_sales * 100).astype(np.int64)
        syn_order_cents = np.bincount(all_order_idx, weights=net_cents, minlength=n_syn_orders).astype(np.int64)

        chunk_size = 50_000
        for start in range(0, n_syn_items, chunk_size):
            end = min(start + chunk_size, n_syn_items)
            batch = [
                (
                    f"ORD-{1_000_001 + int(all_order_idx[j])}",
                    prod_ids[int(prod_idx[j])],
                    int(quantities[j]),
                    f"{ups[j]:.2f}",
                    f"{discounts[j]:.2f}",
                    f"{taxes[j]:.2f}",
                    f"{ship_costs[j]:.2f}",
                    f"{net_sales[j]:.2f}",
                    f"{profits[j]:.2f}",
                )
                for j in range(start, end)
            ]
            writer.writerows(batch)

    # 3. Synthesize 211,884 orders with Pareto-weighted repeat customers, seasonal & evening peaks
    cust_ranks = np.arange(1, len(customer_ids) + 1, dtype=np.float64)
    cust_w = 1.0 / np.power(cust_ranks, 0.45)
    cust_w /= cust_w.sum()

    syn_cust_idx = rng.choice(len(customer_ids), size=n_syn_orders, p=cust_w)
    syn_dates = build_date_pool(rng, n_syn_orders)
    syn_times = build_time_pool(rng, n_syn_orders)
    syn_status = rng.choice(ORDER_STATUSES, size=n_syn_orders, p=ORDER_STATUS_P)
    syn_channel = rng.choice(SALES_CHANNELS, size=n_syn_orders, p=SALES_CHANNEL_P)
    syn_pay_method = rng.choice(PAYMENT_METHODS, size=n_syn_orders, p=PAYMENT_METHOD_P)
    syn_currency = rng.choice(CURRENCIES, size=n_syn_orders, p=CURRENCY_P)
    syn_ship = rng.choice(SHIPPING_METHODS, size=n_syn_orders, p=SHIPPING_METHOD_P)
    syn_wh = rng.choice(WAREHOUSES, size=n_syn_orders)

    with orders_dst.open("w", encoding="utf-8", newline="") as fout:
        writer = csv.writer(fout, lineterminator="\n")
        for row in raw_orders:
            oid = row[0]
            total = order_totals_cents.get(oid, 0) / 100.0
            writer.writerow([*row[:11], f"{total:.2f}", row[11]])

        for i in range(n_syn_orders):
            oid = f"ORD-{1_000_001 + i}"
            st = syn_status[i]
            if st == "Cancelled":
                p_st = "Failed"
            elif st == "Returned":
                p_st = "Refunded"
            elif st == "Pending":
                p_st = "Pending"
            else:
                p_st = "Paid"
            dt = syn_dates[i]
            tm = syn_times[i]
            total = int(syn_order_cents[i]) / 100.0
            writer.writerow([
                oid,
                customer_ids[int(syn_cust_idx[i])],
                dt,
                tm,
                st,
                syn_channel[i],
                syn_pay_method[i],
                p_st,
                syn_currency[i],
                syn_ship[i],
                syn_wh[i],
                f"{total:.2f}",
                f"{dt} {tm}",
            ])

    top_k = int(len(prod_ids) * 0.20)
    top_share = float(np.isin(prod_idx, np.arange(top_k)).mean() * 100.0)
    peak_hour_share = float(sum(1 for t in syn_times if 18 <= int(t[:2]) <= 22) / n_syn_orders * 100.0)
    nov_dec_share = float(sum(1 for d in syn_dates if d[5:7] in ("11", "12")) / n_syn_orders * 100.0)

    return {
        "top20_product_share_pct": top_share,
        "peak_hour_18_22_pct": peak_hour_share,
        "nov_dec_seasonal_pct": nov_dec_share,
    }


def run_mysql_sql(
    mysql_bin: str,
    host: str,
    port: int,
    user: str,
    password: str,
    database: str,
    sql_text: str,
    capture: bool = False,
) -> subprocess.CompletedProcess[str]:
    env = os.environ.copy()
    env["MYSQL_PWD"] = password
    cmd = [
        mysql_bin,
        "-h", host,
        "-P", str(port),
        "-u", user,
        "--local-infile=1",
        "--default-character-set=utf8mb4",
        database,
    ]
    return subprocess.run(
        cmd,
        input=sql_text,
        text=True,
        encoding="utf-8",
        env=env,
        capture_output=capture,
        check=True,
    )


def load_into_mysql(
    mysql_bin: str,
    host: str,
    port: int,
    user: str,
    password: str,
    database: str,
    raw_dir: Path,
) -> None:
    def sql_path(name: str) -> str:
        return str((raw_dir / name).resolve()).replace("\\", "/")

    sql = f"""
SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;
SET UNIQUE_CHECKS = 0;
SET AUTOCOMMIT = 0;

TRUNCATE TABLE order_items;
TRUNCATE TABLE orders;
TRUNCATE TABLE products;
TRUNCATE TABLE customers;

LOAD DATA LOCAL INFILE '{sql_path("generated_customers.csv")}'
INTO TABLE customers
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\\n'
(customer_id, customer_name, customer_age, gender, customer_segment, customer_city, customer_state, customer_country, region, customer_postal_code, customer_acquisition_cost, @phone_hex, created_at)
SET phone_encrypted = UNHEX(@phone_hex);

LOAD DATA LOCAL INFILE '{sql_path("generated_products.csv")}'
INTO TABLE products
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\\n'
(product_id, product_name, product_category, product_subcategory, brand, supplier, unit_price, product_cost, stock, product_rating, created_at);

LOAD DATA LOCAL INFILE '{sql_path("generated_orders.csv")}'
INTO TABLE orders
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\\n'
(order_id, customer_id, order_date, order_time, order_status, sales_channel, payment_method, payment_status, currency, shipping_method, warehouse, total_amount, created_at);

LOAD DATA LOCAL INFILE '{sql_path("generated_order_items.csv")}'
INTO TABLE order_items
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\\n'
(order_id, product_id, quantity, unit_price, discount_amount, tax_amount, shipping_cost, net_sales, profit);

COMMIT;
SET UNIQUE_CHECKS = 1;
SET FOREIGN_KEY_CHECKS = 1;
SET AUTOCOMMIT = 1;

ANALYZE TABLE customers, products, orders, order_items, users, audit_logs;
"""
    run_mysql_sql(mysql_bin, host, port, user, password, database, sql, capture=False)


def verify_mysql(
    mysql_bin: str, host: str, port: int, user: str, password: str, database: str
) -> None:
    verify_sql = """
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM customers
UNION ALL SELECT 'products', COUNT(*) FROM products
UNION ALL SELECT 'orders', COUNT(*) FROM orders
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL SELECT 'users', COUNT(*) FROM users
UNION ALL SELECT 'audit_logs', COUNT(*) FROM audit_logs;

SELECT table_name, table_rows,
       ROUND(data_length/1024/1024, 2) AS data_mb,
       ROUND(index_length/1024/1024, 2) AS index_mb
FROM information_schema.TABLES
WHERE table_schema = DATABASE()
ORDER BY data_length DESC;

SELECT
  (SELECT COUNT(*) FROM orders o LEFT JOIN customers c ON c.customer_id = o.customer_id WHERE c.customer_id IS NULL) AS orphan_orders_customer,
  (SELECT COUNT(*) FROM order_items oi LEFT JOIN orders o ON o.order_id = oi.order_id WHERE o.order_id IS NULL) AS orphan_items_order,
  (SELECT COUNT(*) FROM order_items oi LEFT JOIN products p ON p.product_id = oi.product_id WHERE p.product_id IS NULL) AS orphan_items_product,
  (SELECT COUNT(*) FROM (
      SELECT o.order_id, o.total_amount, COALESCE(SUM(oi.net_sales), 0) AS calc_total
      FROM orders o
      LEFT JOIN order_items oi ON oi.order_id = o.order_id
      GROUP BY o.order_id, o.total_amount
      HAVING ABS(o.total_amount - calc_total) > 0.01
  ) t) AS mismatched_order_totals;
"""
    res = run_mysql_sql(mysql_bin, host, port, user, password, database, verify_sql, capture=True)
    print("\n=== VERIFIKASI MYSQL (TAHAP 2) ===")
    print(res.stdout.strip())


def main() -> int:
    parser = argparse.ArgumentParser(description="OmniStore >= 1,000,000-row dataset generator & MySQL loader")
    parser.add_argument("--host", default="127.0.0.1", help="MySQL host (default: 127.0.0.1)")
    parser.add_argument("--port", type=int, default=0, help="MySQL port (auto-detects 3307 or .env)")
    parser.add_argument("--user", default="root", help="MySQL user (default: root)")
    parser.add_argument("--database", default="", help="Target database (default: from .env or omnistore_db)")
    parser.add_argument("--mysql-bin", default="", help="Path to mysql CLI executable")
    parser.add_argument("--seed", type=int, default=42, help="Deterministic RNG seed (default: 42)")
    parser.add_argument("--csv-only", action="store_true", help="Only generate CSVs without loading MySQL")
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    raw_dir = repo_root / "raw_dataset"
    env = load_env(repo_root / ".env")

    port = args.port or detect_port(args.host, env)
    database = args.database or env.get("MYSQL_DATABASE", "omnistore_db")
    password = env.get("MYSQL_ROOT_PASSWORD", "")
    aes_secret = env.get("AES_SECRET_KEY", "OmniStore-Default-AES-Key-2026")

    if not args.csv_only and not password:
        print("ERROR: MYSQL_ROOT_PASSWORD tidak ditemukan di .env.", file=sys.stderr)
        return 1

    rng = np.random.default_rng(args.seed)
    t0 = time.perf_counter()

    print(f"[1/4] Membuat generated_customers.csv ({TARGET_CUSTOMERS:,} baris + AES-256)...")
    customer_ids = generate_customers(raw_dir, rng, aes_secret)

    print(f"[2/4] Membuat generated_products.csv ({TARGET_PRODUCTS:,} baris, stok 500..5000)...")
    prod_ids, prod_prices, prod_costs = generate_products(raw_dir, rng)

    print(f"[3/4] Membuat generated_orders.csv ({TARGET_ORDERS:,}) & generated_order_items.csv ({TARGET_ORDER_ITEMS:,})...")
    dist_stats = generate_orders_and_items(raw_dir, rng, customer_ids, prod_ids, prod_prices, prod_costs)

    t_csv = time.perf_counter() - t0
    print(
        f"      Selesai generate CSV dalam {t_csv:.2f} detik | "
        f"Pareto Top-20% produk: {dist_stats['top20_product_share_pct']:.1f}% | "
        f"Jam 18-22: {dist_stats['peak_hour_18_22_pct']:.1f}% | "
        f"Nov-Des: {dist_stats['nov_dec_seasonal_pct']:.1f}%"
    )

    if args.csv_only:
        print("[4/4] Mode --csv-only aktif, melewati proses LOAD DATA LOCAL INFILE.")
        return 0

    mysql_bin = detect_mysql_bin(args.mysql_bin or None)
    print(f"[4/4] Memuat ke MySQL ({args.host}:{port}/{database}) via LOAD DATA LOCAL INFILE...")
    t_load_start = time.perf_counter()
    load_into_mysql(mysql_bin, args.host, port, args.user, password, database, raw_dir)
    t_load = time.perf_counter() - t_load_start
    t_total = time.perf_counter() - t0

    print("\n=== RINGKASAN WAKTU EKSEKUSI ===")
    print(f"Generate CSV : {t_csv:.2f} detik")
    print(f"Load MySQL   : {t_load:.2f} detik")
    print(f"Total Waktu  : {t_total:.2f} detik ({t_total / 60:.2f} menit)")

    verify_mysql(mysql_bin, args.host, port, args.user, password, database)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
