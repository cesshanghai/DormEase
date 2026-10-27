<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Announcement extends Model
{
    protected $primaryKey = 'announcement_id';
    public $timestamps = false; // the ERD only has posted_at
    protected $guarded = [];

    protected function casts(): array
    {
        return ['posted_at' => 'datetime'];
    }

    public function poster(): BelongsTo
    {
        return $this->belongsTo(User::class, 'posted_by', 'user_id');
    }

    // Logged-in tenants: public + private (stored as 'tenants')
    public function scopeForTenants(Builder $query): Builder
    {
        return $query->whereIn('audience', ['public', 'tenants']);
    }

    // Visitors who are not logged in: public + guests-only
    public function scopeForGuests(Builder $query): Builder
    {
        return $query->whereIn('audience', ['public', 'guests']);
    }
}