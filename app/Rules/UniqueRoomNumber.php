<?php

namespace App\Rules;

use App\Models\Room;
use Closure;
use Illuminate\Contracts\Validation\ValidationRule;

class UniqueRoomNumber implements ValidationRule
{
    public function __construct(private ?int $ignoreRoomId = null) {}

    /**
     * "Room 5", "R-5", "5", "05" -> all become "5"
     * If there are no digits at all, compare the lowercase text instead.
     */
    public static function normalize(string $value): string
    {
        $digits = preg_replace('/\D+/', '', $value);

        if ($digits !== '') {
            return ltrim($digits, '0') ?: '0';
        }

        return mb_strtolower(trim($value));
    }

    public function validate(string $attribute, mixed $value, Closure $fail): void
    {
        $needle = self::normalize((string) $value);

        $duplicate = Room::query()
            ->when($this->ignoreRoomId, fn ($q) => $q->where('room_id', '!=', $this->ignoreRoomId))
            ->pluck('room_number')
            ->first(fn ($existing) => self::normalize($existing) === $needle);

        if ($duplicate) {
            $fail("Room number already exists (matches \"{$duplicate}\").");
        }
    }
}