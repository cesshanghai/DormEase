<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Casts\Attribute;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class MaintenanceRequest extends Model
{
    /** @use HasFactory<\Database\Factories\MaintenanceRequestFactory> */
    use HasFactory;

    protected $primaryKey = 'request_id';
    public const UPDATED_AT = null; // created_at lang ang meron sa ERD
    protected $guarded = [];

    protected function casts(): array
    {
        return ['resolved_at' => 'datetime'];
    }

    /**
     * Always hand the browser a host-independent path such as
     * /storage/maintenance/photo.jpg, even if the database holds a full address
     * like http://192.168.0.236:8000/storage/maintenance/photo.jpg
     * (saved when the tenant used the app from a phone on the Wi-Fi).
     * External URLs (not under /storage/) are returned unchanged.
     */
    protected function photoUrl(): Attribute
    {
        return Attribute::get(function ($value) {
            if (! $value) {
                return null;
            }

            if (preg_match('#^https?://#i', $value)) {
                $path = parse_url($value, PHP_URL_PATH) ?: '';
                $pos = strpos($path, '/storage/');

                return $pos !== false ? substr($path, $pos) : $value;
            }

            $value = '/'.ltrim($value, '/');

            return str_starts_with($value, '/storage/') ? $value : '/storage'.$value;
        });
    }

    public function tenant(): BelongsTo
    {
        return $this->belongsTo(TenantProfile::class, 'tenant_id', 'tenant_id');
    }

    public function room(): BelongsTo
    {
        return $this->belongsTo(Room::class, 'room_id', 'room_id');
    }

    public function assignee(): BelongsTo
    {
        return $this->belongsTo(User::class, 'assigned_to', 'user_id');
    }
}