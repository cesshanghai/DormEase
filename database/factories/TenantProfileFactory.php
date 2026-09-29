<?php

namespace Database\Factories;

use App\Models\Room;
use App\Models\User;
use Illuminate\Database\Eloquent\Factories\Factory;

class TenantProfileFactory extends Factory
{
    public function definition(): array
    {
        return [
            'user_id' => User::factory(),
            'room_id' => Room::factory(),
            'bed_number' => fake()->randomElement(['A', 'B', 'C', 'D']),
            'emergency_contact' => fake()->name().' - '.fake()->numerify('09#########'),
            'move_in_date' => fake()->dateTimeBetween('-1 year', 'now'),
            'status' => 'active',
        ];
    }
}