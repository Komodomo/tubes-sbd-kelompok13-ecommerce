<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Customer extends Model
{
    protected $table = 'customers';
    protected $primaryKey = 'customer_id';
    public $incrementing = false;
    protected $keyType = 'string';
    const UPDATED_AT = null;

    protected $fillable = [
        'customer_id',
        'customer_name',
        'customer_age',
        'gender',
        'customer_segment',
        'customer_city',
        'customer_state',
        'customer_country',
        'region',
        'customer_postal_code',
        'customer_acquisition_cost',
        'phone_encrypted',
    ];

    protected $hidden = [
        'phone_encrypted',
    ];

    protected $casts = [
        'customer_age' => 'integer',
        'customer_acquisition_cost' => 'float',
    ];
}
