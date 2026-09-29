<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Announcement extends Model
{
    /** @use HasFactory<\Database\Factories\AnnouncementFactory> */
    use HasFactory;

    protected $primaryKey = 'announcement_id';
    public $timestamps = false; // may sariling posted_at

    protected $fillable = ['posted_by', 'title', 'message'];

    protected function casts(): array
    {
        return ['posted_at' => 'datetime'];
    }

    public function author(): BelongsTo
    {
        return $this->belongsTo(User::class, 'posted_by', 'user_id');
    }
}