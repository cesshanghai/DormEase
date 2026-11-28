<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Str;
use Illuminate\Support\Carbon;

/** @property Carbon|null $birth_date */
class TenantApplication extends Model
{
    protected $primaryKey = 'application_id';
    protected $guarded = [];

    protected function casts(): array
    {
        return [
            'birth_date' => 'date',
            'reviewed_at' => 'datetime',
            'deposit' => 'decimal:2',
        ];
    }

    public function getRouteKeyName(): string
    {
        return 'application_id';
    }

    public function room(): BelongsTo
    {
        return $this->belongsTo(Room::class, 'room_id', 'room_id');
    }

    public function tenant(): BelongsTo
    {
        return $this->belongsTo(TenantProfile::class, 'tenant_id', 'tenant_id');
    }

    public function reviewer(): BelongsTo
    {
        return $this->belongsTo(User::class, 'reviewed_by', 'user_id');
    }

    /** "First Middle Last" */
    public function getFullNameAttribute(): string
    {
        return trim(implode(' ', array_filter([$this->first_name, $this->middle_name, $this->last_name])));
    }

    /** "Last, First Middle" (the order used on the Tenant Information Sheet) */
    public function getFormalNameAttribute(): string
    {
        $rest = trim(implode(' ', array_filter([$this->first_name, $this->middle_name])));

        return "{$this->last_name}, {$rest}";
    }

    public function getAgeAttribute(): int
    {
        return $this->birth_date ? $this->birth_date->age : 0;
    }

    /** Short code the applicant uses to check their application, e.g. DE-7K3QX9 */
    public static function newReference(): string
    {
        do {
            $ref = 'DE-' . strtoupper(Str::random(6));
        } while (static::where('reference', $ref)->exists());

        return $ref;
    }
}
