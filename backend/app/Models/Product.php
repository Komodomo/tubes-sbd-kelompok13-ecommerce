<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Product extends Model
{
    protected $table = 'products';
    protected $primaryKey = 'product_id';
    public $incrementing = false;
    protected $keyType = 'string';
    const UPDATED_AT = null;

    protected $fillable = [
        'product_id',
        'product_name',
        'product_category',
        'product_subcategory',
        'brand',
        'supplier',
        'unit_price',
        'product_cost',
        'stock',
        'product_rating',
    ];

    protected $casts = [
        'unit_price' => 'float',
        'product_cost' => 'float',
        'stock' => 'integer',
        'product_rating' => 'float',
    ];
}
