<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Order extends Model
{
    protected $table = 'orders';
    protected $primaryKey = 'order_id';
    public $incrementing = false;
    protected $keyType = 'string';
    const UPDATED_AT = null;

    protected $fillable = [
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
    ];

    protected $casts = [
        'total_amount' => 'float',
    ];

    public function customer()
    {
        return $this->belongsTo(Customer::class, 'customer_id', 'customer_id');
    }

    public function items()
    {
        return $this->hasMany(OrderItem::class, 'order_id', 'order_id');
    }
}
