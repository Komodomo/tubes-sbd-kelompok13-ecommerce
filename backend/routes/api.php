<?php

use App\Http\Controllers\Api\AuthController;
use App\Http\Controllers\Api\CustomerController;
use App\Http\Controllers\Api\DemoSqliController;
use App\Http\Controllers\Api\OrderController;
use App\Http\Controllers\Api\ProductController;
use App\Http\Controllers\Api\ReportController;
use App\Http\Controllers\Api\SecurityController;
use Illuminate\Support\Facades\Route;

// Public health & auth login
Route::get('/health', fn () => response()->json(['status' => 'ok', 'service' => 'omnistore-api']));
Route::post('/auth/login', [AuthController::class, 'login']);

// Local SQL Injection comparison demo endpoints (Rubric Stage 6)
Route::prefix('demo')->group(function () {
    Route::get('/sqli-vulnerable', [DemoSqliController::class, 'vulnerable']);
    Route::get('/sqli-secure', [DemoSqliController::class, 'secure']);
});

// Authenticated API routes (Bearer Token via Laravel Sanctum)
Route::middleware('auth:sanctum')->group(function () {
    Route::get('/auth/me', [AuthController::class, 'me']);
    Route::post('/auth/logout', [AuthController::class, 'logout']);

    // Products: admin full CRUD; operator & manager read-only (operator hides product_cost)
    Route::get('/products', [ProductController::class, 'index']);
    Route::get('/products/{id}', [ProductController::class, 'show']);
    Route::middleware('role:admin')->group(function () {
        Route::post('/products', [ProductController::class, 'store']);
        Route::put('/products/{id}', [ProductController::class, 'update']);
        Route::delete('/products/{id}', [ProductController::class, 'destroy']);
    });

    // Customers: AES-256-CBC encrypted phone PII
    Route::get('/customers', [CustomerController::class, 'index']);
    Route::get('/customers/{id}', [CustomerController::class, 'show']);
    Route::middleware('role:admin')->group(function () {
        Route::post('/customers', [CustomerController::class, 'store']);
        Route::put('/customers/{id}', [CustomerController::class, 'update']);
        Route::delete('/customers/{id}', [CustomerController::class, 'destroy']);
    });

    // Orders: paginated search & filter + multi-table InnoDB checkout transaction
    Route::get('/orders', [OrderController::class, 'index']);
    Route::get('/orders/{id}', [OrderController::class, 'show']);
    Route::post('/orders/checkout', [OrderController::class, 'checkout'])
        ->middleware('role:admin,operator');

    // Reports: monthly revenue/profit, top 10 products, sales channel breakdown
    Route::get('/reports/summary', [ReportController::class, 'summary'])
        ->middleware('role:admin,manager');

    // Security Audit Trail: admin role only
    Route::get('/security/audit-logs', [SecurityController::class, 'auditLogs'])
        ->middleware('role:admin');
});
