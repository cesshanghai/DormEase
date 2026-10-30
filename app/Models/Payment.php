<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Casts\Attribute;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Payment extends Model
{
    /** @use HasFactory<\Database\Factories\PaymentFactory> */
    use HasFactory;

    protected $primaryKey = 'payment_id';
    public $timestamps = false;
    protected $guarded = [];

    protected $appends = ['admin_signature_url'];

    protected function casts(): array
    {
        return [
            'amount' => 'decimal:2',
            'due_date' => 'date',
            'payment_date' => 'date',
        ];
    }

    protected function proofImageUrl(): Attribute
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

    /** Admin signature snapshot as a browser-ready URL. */
    protected function adminSignatureUrl(): Attribute
    {
        return Attribute::get(function () {
            $p = $this->attributes['admin_signature'] ?? null;

            return $p ? '/storage/'.ltrim($p, '/') : null;
        });
    }

    /** Tenant signature: data-URLs pass through, stored paths become /storage URLs. */
    protected function tenantSignature(): Attribute
    {
        return Attribute::get(function ($value) {
            if (! $value) {
                return null;
            }
            if (str_starts_with($value, 'data:') || preg_match('#^https?://#i', $value)) {
                return $value;
            }
            $value = '/'.ltrim($value, '/');

            return str_starts_with($value, '/storage/') ? $value : '/storage'.$value;
        });
    }

    public function tenant(): BelongsTo
    {
        return $this->belongsTo(TenantProfile::class, 'tenant_id', 'tenant_id');
    }

    public function verifier(): BelongsTo
    {
        return $this->belongsTo(User::class, 'recorded_or_verified_by', 'user_id');
    }
}