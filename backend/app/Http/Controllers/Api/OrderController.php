<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\Product;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Throwable;

class OrderController extends Controller
{
    public function index(Request $request)
    {
        $limit = min(max((int) $request->input('limit', 20), 1), 100);

        $query = DB::table('orders')
            ->select([
                'order_id',
                'customer_id',
                'order_date',
                'order_time',
                'order_status',
                'sales_channel',
                'payment_method',
                'payment_status',
                'currency',
                'shipping_method',
                'warehouse',
                'total_amount',
                'created_at',
            ]);

        if ($status = $request->input('status')) {
            $query->where('order_status', $status);
        }

        if ($channel = $request->input('channel')) {
            $query->where('sales_channel', $channel);
        }

        if ($search = $request->input('search')) {
            $query->where(function ($q) use ($search) {
                $q->where('order_id', 'like', "{$search}%")
                    ->orWhere('customer_id', 'like', "{$search}%");
            });
        }

        $orders = $query
            ->orderByDesc('order_date')
            ->orderByDesc('order_time')
            ->paginate($limit);

        return response()->json($orders);
    }

    public function show(string $id)
    {
        $order = Order::with('items')->find($id);

        if (!$order) {
            return response()->json(['message' => 'Order not found'], 404);
        }

        return response()->json($order);
    }

    public function checkout(Request $request)
    {
        $validated = $request->validate([
            'customer_id' => ['required', 'string', 'max:15', 'exists:customers,customer_id'],
            'sales_channel' => ['required', 'in:Mobile App,Website,Social Media,Marketplace'],
            'payment_method' => ['required', 'string', 'max:30'],
            'warehouse' => ['required', 'string', 'max:15'],
            'shipping_method' => ['sometimes', 'string', 'max:30'],
            'currency' => ['sometimes', 'string', 'size:3'],
            'items' => ['required', 'array', 'min:1'],
            'items.*.product_id' => ['required', 'string', 'max:15'],
            'items.*.quantity' => ['required', 'integer', 'min:1'],
        ]);

        // Sort items by product_id to prevent InnoDB deadlocks under high concurrency
        $itemsInput = $validated['items'];
        usort($itemsInput, fn ($a, $b) => strcmp($a['product_id'], $b['product_id']));

        DB::beginTransaction();

        try {
            $orderId = 'ORD-' . strtoupper(substr(bin2hex(random_bytes(5)), 0, 10));
            $now = now();
            $totalAmount = 0.0;
            $preparedItems = [];

            foreach ($itemsInput as $item) {
                $product = Product::where('product_id', $item['product_id'])
                    ->lockForUpdate()
                    ->first();

                if (!$product) {
                    DB::rollBack();

                    return response()->json([
                        'message' => "Product not found: {$item['product_id']}",
                    ], 404);
                }

                $qty = (int) $item['quantity'];

                if ($product->stock < $qty) {
                    DB::rollBack();

                    return response()->json([
                        'message' => 'Insufficient stock',
                        'product_id' => $product->product_id,
                        'available_stock' => $product->stock,
                        'requested_quantity' => $qty,
                    ], 400);
                }

                $product->stock = $product->stock - $qty;
                $product->save();

                $unitPrice = round((float) $product->unit_price, 2);
                $unitCost = round((float) $product->product_cost, 2);
                $gross = round($unitPrice * $qty, 2);
                $discount = 0.00;
                $tax = round($gross * 0.08, 2);
                $shipping = 10.00;
                $netSales = round($gross - $discount + $tax + $shipping, 2);
                $profit = round(($gross - $discount) - ($unitCost * $qty), 2);

                $totalAmount = round($totalAmount + $netSales, 2);

                $preparedItems[] = [
                    'order_id' => $orderId,
                    'product_id' => $product->product_id,
                    'quantity' => $qty,
                    'unit_price' => $unitPrice,
                    'discount_amount' => $discount,
                    'tax_amount' => $tax,
                    'shipping_cost' => $shipping,
                    'net_sales' => $netSales,
                    'profit' => $profit,
                ];
            }

            $order = Order::create([
                'order_id' => $orderId,
                'customer_id' => $validated['customer_id'],
                'order_date' => $now->toDateString(),
                'order_time' => $now->toTimeString(),
                'order_status' => 'Completed',
                'sales_channel' => $validated['sales_channel'],
                'payment_method' => $validated['payment_method'],
                'payment_status' => 'Paid',
                'currency' => $validated['currency'] ?? 'USD',
                'shipping_method' => $validated['shipping_method'] ?? 'Standard',
                'warehouse' => $validated['warehouse'],
                'total_amount' => $totalAmount,
            ]);

            foreach ($preparedItems as $itemData) {
                OrderItem::create($itemData);
            }

            DB::commit();

            return response()->json([
                'message' => 'Checkout completed successfully',
                'order' => $order->load('items'),
            ], 201);
        } catch (Throwable $e) {
            DB::rollBack();

            return response()->json([
                'message' => 'Checkout transaction failed',
                'error' => $e->getMessage(),
            ], 500);
        }
    }
}
