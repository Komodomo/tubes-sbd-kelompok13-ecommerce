<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class DemoSqliController extends Controller
{
    /**
     * LOCAL DEMO ONLY — Intentionally vulnerable to SQL Injection via raw concatenation.
     * Example payload: ?q=' OR '1'='1
     */
    public function vulnerable(Request $request)
    {
        $q = (string) $request->query('q', '');

        $sql = "SELECT product_id, product_name, unit_price, stock FROM products WHERE product_name LIKE '%" . $q . "%'";
        $rows = DB::select($sql);

        return response()->json([
            'mode' => 'vulnerable',
            'executed_query' => $sql,
            'count' => count($rows),
            'data' => $rows,
        ]);
    }

    /**
     * Secure version using parameterized prepared statement + input validation.
     * Same payload (?q=' OR '1'='1) safely returns 0 rows.
     */
    public function secure(Request $request)
    {
        $validated = $request->validate([
            'q' => ['nullable', 'string', 'max:100'],
        ]);

        $q = $validated['q'] ?? '';

        $rows = DB::select(
            'SELECT product_id, product_name, unit_price, stock FROM products WHERE product_name LIKE ?',
            ['%' . $q . '%']
        );

        return response()->json([
            'mode' => 'secure',
            'parameterized_input' => '%' . $q . '%',
            'count' => count($rows),
            'data' => $rows,
        ]);
    }
}
