<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Room extends Model
{
    use HasFactory;

    protected $primaryKey = 'room_id';
    public $timestamps = false;
    protected $guarded = [];

    protected function casts(): array
    {
        return ['monthly_rate' => 'decimal:2'];
    }

    public function getRouteKeyName(): string
    {
        return 'room_id';
    }

    public function tenants(): HasMany
    {
        return $this->hasMany(TenantProfile::class, 'room_id', 'room_id');
    }

    public function maintenanceRequests(): HasMany
    {
        return $this->hasMany(MaintenanceRequest::class, 'room_id', 'room_id');
    }
}