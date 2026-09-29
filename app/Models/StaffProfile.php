<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class StaffProfile extends Model
{
    protected $primaryKey = 'staff_id';

    protected $fillable = ['user_id', 'position', 'status', 'hired_date'];

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class, 'user_id', 'user_id');
    }

    public function getRouteKeyName(): string
    {
        return 'staff_id';
    }
}