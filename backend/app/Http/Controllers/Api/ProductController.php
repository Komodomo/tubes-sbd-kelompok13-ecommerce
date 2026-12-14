<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Product;
use Illuminate\Http\Request;

class ProductController extends Controller
{
    public function index(Request $request)
    {
        $limit = min(max((int) $request->input('limit', 20), 1), 100);
        $user = $request->user();

        $query = Product::query();

        if ($user && $user->role === 'operator') {
            $query->select([
                'product_id',
                'product_name',
                'product_category',
                'product_subcategory',
                'brand',
                'supplier',
                'unit_price',
                'stock',
                'product_rating',
                'created_at',
            ]);
        }

        if ($search = $request->input('search')) {
            $query->where(function ($q) use ($search) {
                $q->where('product_id', 'like', "%{$search}%")
                    ->orWhere('product_name', 'like', "%{$search}%")
                    ->orWhere('brand', 'like', "%{$search}%");
            });
        }

        if ($category = $request->input('category')) {
            $query->where('product_category', $category);
        }

        $products = $query->orderBy('product_id')->paginate($limit);

        return response()->json($products);
    }

    public function show(Request $request, string $id)
    {
        $product = Product::find($id);

        if (!$product) {
            return response()->json(['message' => 'Product not found'], 404);
        }

        if ($request->user()?->role === 'operator') {
            $product->makeHidden('product_cost');
        }

        return response()->json($product);
    }

    public function store(Request $request)
    {
        $validated = $request->validate([
            'product_id' => ['required', 'string', 'max:15', 'unique:products,product_id'],
            'product_name' => ['required', 'string', 'max:150'],
            'product_category' => ['required', 'string', 'max:50'],
            'product_subcategory' => ['required', 'string', 'max:50'],
            'brand' => ['required', 'string', 'max:60'],
            'supplier' => ['required', 'string', 'max:80'],
            'unit_price' => ['required', 'numeric', 'min:0'],
            'product_cost' => ['required', 'numeric', 'min:0'],
            'stock' => ['sometimes', 'integer', 'min:0'],
            'product_rating' => ['sometimes', 'numeric', 'min:0', 'max:5'],
        ]);

        $product = Product::create($validated);

        return response()->json([
            'message' => 'Product created',
            'data' => $product,
        ], 201);
    }

    public function update(Request $request, string $id)
    {
        $product = Product::find($id);

        if (!$product) {
            return response()->json(['message' => 'Product not found'], 404);
        }

        $validated = $request->validate([
            'product_name' => ['sometimes', 'string', 'max:150'],
            'product_category' => ['sometimes', 'string', 'max:50'],
            'product_subcategory' => ['sometimes', 'string', 'max:50'],
            'brand' => ['sometimes', 'string', 'max:60'],
            'supplier' => ['sometimes', 'string', 'max:80'],
            'unit_price' => ['sometimes', 'numeric', 'min:0'],
            'product_cost' => ['sometimes', 'numeric', 'min:0'],
            'stock' => ['sometimes', 'integer', 'min:0'],
            'product_rating' => ['sometimes', 'numeric', 'min:0', 'max:5'],
        ]);

        $product->update($validated);

        return response()->json([
            'message' => 'Product updated',
            'data' => $product->fresh(),
        ]);
    }

    public function destroy(string $id)
    {
        $product = Product::find($id);

        if (!$product) {
            return response()->json(['message' => 'Product not found'], 404);
        }

        $product->delete();

        return response()->json([
            'message' => 'Product deleted',
        ]);
    }
}
