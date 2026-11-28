<?php

namespace App\Models;

use App\Notifications\AdminResetPassword;
use Database\Factories\UserFactory;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\HasOne;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;
use Illuminate\Support\Facades\Hash;

class User extends Authenticatable
{
    /** @use HasFactory<UserFactory> */
    use HasFactory, Notifiable;

    protected $primaryKey = 'user_id';

    protected $fillable = [
        'username',
        'email',
        'password_hash',
        'must_change_password',
        'role',
        'position',
        'full_name',
        'contact_number',
        'signature_path',
    ];

    protected $hidden = [
        'password_hash',
        'remember_token',
    ];

    /** Users table only has created_at. */
    public const UPDATED_AT = null;

    protected function casts(): array
    {
        return [
            'password_hash' => 'hashed',
            'must_change_password' => 'boolean',
        ];
    }

    public function getIdAttribute(): mixed
    {
        return $this->attributes['user_id'] ?? $this->attributes['id'] ?? null;
    }

    public function getPasswordAttribute(): string
    {
        return $this->password_hash ?? '';
    }

    public function setPasswordAttribute(string $value): void
    {
        $this->attributes['password_hash'] = Hash::make($value);
    }

    public function getAuthPasswordName(): string
    {
        return 'password_hash';
    }

    public function getAuthPassword(): string
    {
        return $this->password_hash;
    }

    /** Admin reset link (points to the admin reset page). */
    public function sendPasswordResetNotification($token): void
    {
        $this->notify(new AdminResetPassword($token));
    }

    public function isAdmin(): bool  { return $this->role === 'admin'; }
    public function isStaff(): bool  { return $this->role === 'staff'; }
    public function isTenant(): bool { return $this->role === 'tenant'; }

    public function tenantProfile(): HasOne
    {
        return $this->hasOne(TenantProfile::class, 'user_id', 'user_id');
    }

    public function staffProfile(): HasOne
    {
        return $this->hasOne(StaffProfile::class, 'user_id', 'user_id');
    }

    public function assignedRequests(): HasMany
    {
        return $this->hasMany(MaintenanceRequest::class, 'assigned_to', 'user_id');
    }

    public function verifiedPayments(): HasMany
    {
        return $this->hasMany(Payment::class, 'recorded_or_verified_by', 'user_id');
    }

    public function announcements(): HasMany
    {
        return $this->hasMany(Announcement::class, 'posted_by', 'user_id');
    }
}