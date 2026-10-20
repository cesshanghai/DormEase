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

    protected function casts(): array
    {
        return [
            'amount' => 'decimal:2',
            'due_date' => 'date',
            'payment_date' => 'date',
        ];
    }

    /**
     * Always hand the browser a host-independent path such as
     * /storage/payment-proofs/photo.jpg, even if the database holds
     * a bare path or a URL saved with a different host (e.g. http://localhost).
     * External URLs (not under /storage/) are returned unchanged.
     */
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

    public function tenant(): BelongsTo
    {
        return $this->belongsTo(TenantProfile::class, 'tenant_id', 'tenant_id');
    }

    public function verifier(): BelongsTo
    {
        return $this->belongsTo(User::class, 'recorded_or_verified_by', 'user_id');
    }
}