#!/usr/bin/env python3
"""Membuat grafik PNG hasil Stepped Stress Test Tahap 4 dari ringkasan CSV."""

from __future__ import annotations

import csv
import shutil
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


def read_rows(csv_path: Path) -> list[dict[str, str]]:
    with csv_path.open("r", encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def main() -> None:
    jmeter_dir = Path(__file__).resolve().parent
    repo_root = jmeter_dir.parent
    stress_dirs = sorted((jmeter_dir / "hasil").glob("stress_*"))
    if not stress_dirs:
        raise FileNotFoundError("Folder hasil stress_* tidak ditemukan.")
    latest = stress_dirs[-1]

    totals = read_rows(latest / "ringkasan_semua_tahap.csv")
    threads = [int(r["Threads"]) for r in totals]
    avg_total = [float(r["Avg(ms)"]) for r in totals]
    p95_total = [float(r["p95(ms)"]) for r in totals]
    tput_total = [float(r["Throughput(req/s)"]) for r in totals]
    err_total = [float(r["Error(%)"]) for r in totals]

    # Ambil Avg per skenario untuk memperlihatkan kontras S1/S2/S4 vs S3
    by_label: dict[str, list[float]] = {
        "S1 Login": [],
        "S2 Cari Pesanan": [],
        "S3 Laporan Summary": [],
        "S4 Checkout": [],
    }
    for r in totals:
        step_csv = latest / r["Tahap"] / "ringkasan.csv"
        step_rows = {row["Label"]: row for row in read_rows(step_csv)}
        for lbl in by_label:
            by_label[lbl].append(float(step_rows[lbl]["Avg(ms)"]))

    plt.rcParams.update({"font.size": 10, "axes.grid": True, "grid.alpha": 0.3})
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14, 5.8), dpi=150)
    x = range(len(threads))
    x_labels = [str(t) for t in threads]

    # Panel 1: Waktu Respons (Avg & p95 Total + Avg per skenario)
    ax1.plot(x, p95_total, marker="o", linewidth=2.5, color="#dc2626", label="p95 Total (ms)")
    ax1.plot(x, avg_total, marker="s", linewidth=2.5, color="#2563eb", label="Avg Total (ms)")
    ax1.plot(x, by_label["S2 Cari Pesanan"], marker="^", linestyle="--", linewidth=1.6, color="#059669", label="Avg S2 Cari Pesanan (ms)")
    ax1.plot(x, by_label["S4 Checkout"], marker="d", linestyle="--", linewidth=1.6, color="#7c3aed", label="Avg S4 Checkout (ms)")
    ax1.axhline(2000, color="#16a34a", linestyle=":", linewidth=2, label="Batas Lulus p95 = 2.000 ms")

    for i, (a, p) in enumerate(zip(avg_total, p95_total)):
        ax1.annotate(f"{p:,.0f}", (i, p), textcoords="offset points", xytext=(0, 8), ha="center", fontsize=8, color="#dc2626", fontweight="bold")
        ax1.annotate(f"{a:,.0f}", (i, a), textcoords="offset points", xytext=(0, 8), ha="center", fontsize=8, color="#2563eb", fontweight="bold")

    ax1.set_title("Waktu Respons vs Jumlah Thread\n(Stepped Stress Test — 120s/Tahap, Timeout 30s)", fontweight="bold")
    ax1.set_xlabel("Jumlah Thread (Pengguna Virtual)")
    ax1.set_ylabel("Waktu Respons (ms)")
    ax1.set_xticks(list(x))
    ax1.set_xticklabels(x_labels)
    ax1.set_ylim(0, 42000)
    ax1.legend(loc="upper left", ncol=2, fontsize=8, framealpha=0.95)

    # Panel 2: Throughput & Error Rate
    ax2_err = ax2.twinx()
    ax2_err.grid(False)

    l1 = ax2.plot(x, tput_total, marker="o", linewidth=2.5, color="#0284c7", label="Throughput (req/s)")
    l2 = ax2_err.plot(x, err_total, marker="s", linewidth=2.5, color="#ea580c", label="Error Rate (%)")
    l3 = ax2_err.axhline(1.0, color="#16a34a", linestyle=":", linewidth=2, label="Batas Lulus Error = 1%")

    for i, (tp, er) in enumerate(zip(tput_total, err_total)):
        ax2.annotate(f"{tp:.2f}", (i, tp), textcoords="offset points", xytext=(0, -15), ha="center", fontsize=8.5, color="#0284c7", fontweight="bold")
        ax2_err.annotate(f"{er:.1f}%", (i, er), textcoords="offset points", xytext=(0, 8), ha="center", fontsize=8.5, color="#ea580c", fontweight="bold")

    ax2.set_title("Throughput & Error Rate vs Jumlah Thread\n(100% Error = Timeout 30s akibat /api/reports/summary)", fontweight="bold")
    ax2.set_xlabel("Jumlah Thread (Pengguna Virtual)")
    ax2.set_ylabel("Throughput (req/detik)", color="#0284c7")
    ax2_err.set_ylabel("Error Rate (%)", color="#ea580c")
    ax2.set_xticks(list(x))
    ax2.set_xticklabels(x_labels)
    ax2.set_ylim(0, 9.5)
    ax2_err.set_ylim(0, 95)

    lines = l1 + l2 + [l3]
    labels = [ln.get_label() for ln in lines]
    ax2.legend(lines, labels, loc="upper left", fontsize=8, framealpha=0.92)

    fig.suptitle("OmniStore OMS — Hasil Stepped Stress Test Apache JMeter (Dataset 1,42 Juta+ Baris)", fontsize=12.5, fontweight="bold", y=0.99)
    fig.tight_layout(rect=[0, 0, 1, 0.94])

    out_jmeter = jmeter_dir / "grafik_stress_test.png"
    out_docs = repo_root / "docs" / "grafik_stress_test.png"
    fig.savefig(out_jmeter, dpi=150)
    shutil.copy2(out_jmeter, out_docs)
    print(f"Grafik tersimpan: {out_jmeter} & {out_docs}")


if __name__ == "__main__":
    main()
