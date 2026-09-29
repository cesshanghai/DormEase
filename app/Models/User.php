<?php

namespace App\Models;

use Database\Factories\UserFactory;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\HasOne;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;

class User extends Authenticatable
{
    /** @use HasFactory<UserFactory> */
    use HasFactory, Notifiable;

    /**
     * Primary key
     */
    protected $primaryKey = 'user_id';

    /**
     * The attributes that are mass assignable.
     */
    protected $fillable = [
        'username',
        'password_hash',
        'role',
        'position',
        'full_name',
        'contact_number',
    ];

    /**
     * The attributes that should be hidden.
     */
    protected $hidden = [
        'password_hash',
        'remember_token',
    ];

    /**
     * Users table only has created_at.
     */
    public const UPDATED_AT = null;

    /**
     * Cast password_hash so it's auto-hashed on assignment.
     */
    protected function casts(): array
    {
        return [
            'password_hash' => 'hashed',
        ];
    }

    /**
     * Tell Laravel which column contains the password.
     */
    public function getAuthPasswordName(): string
    {
        return 'password_hash';
    }

    public function getAuthPassword(): string
    {
        return $this->password_hash;
    }

    /**
     * Role helpers
     */
    public function isAdmin(): bool
    {
        return $this->role === 'admin';
    }

    public function isStaff(): bool
    {
        return $this->role === 'staff';
    }

    public function isTenant(): bool
    {
        return $this->role === 'tenant';
    }

    /**
     * Relationships
     */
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