<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Support\Facades\DB;

class ReportController extends Controller
{
    public function summary()
    {
        $monthlySales = DB::table('orders as o')
            ->join('order_items as oi', 'oi.order_id', '=', 'o.order_id')
            ->selectRaw("DATE_FORMAT(o.order_date, '%Y-%m') AS month")
            ->selectRaw('COUNT(DISTINCT o.order_id) AS total_orders')
            ->selectRaw('ROUND(SUM(oi.net_sales), 2) AS total_revenue')
            ->selectRaw('ROUND(SUM(oi.profit), 2) AS total_profit')
            ->groupByRaw("DATE_FORMAT(o.order_date, '%Y-%m')")
            ->orderBy('month')
            ->get();

        $topProducts = DB::table('order_items as oi')
            ->join('products as p', 'p.product_id', '=', 'oi.product_id')
            ->select([
                'p.product_id',
                'p.product_name',
                'p.product_category',
                'p.brand',
            ])
            ->selectRaw('SUM(oi.quantity) AS total_units_sold')
            ->selectRaw('ROUND(SUM(oi.net_sales), 2) AS total_revenue')
            ->selectRaw('ROUND(SUM(oi.profit), 2) AS total_profit')
            ->groupBy('p.product_id', 'p.product_name', 'p.product_category', 'p.brand')
            ->orderByDesc('total_units_sold')
            ->limit(10)
            ->get();

        $channelBreakdown = DB::table('orders as o')
            ->join('order_items as oi', 'oi.order_id', '=', 'o.order_id')
            ->select('o.sales_channel')
            ->selectRaw('COUNT(DISTINCT o.order_id) AS total_orders')
            ->selectRaw('SUM(oi.quantity) AS total_units_sold')
            ->selectRaw('ROUND(SUM(oi.net_sales), 2) AS total_revenue')
            ->selectRaw('ROUND(SUM(oi.profit), 2) AS total_profit')
            ->groupBy('o.sales_channel')
            ->orderByDesc('total_revenue')
            ->get();

        return response()->json([
            'monthly_sales' => $monthlySales,
            'top_products' => $topProducts,
            'channel_breakdown' => $channelBreakdown,
        ]);
    }
}
