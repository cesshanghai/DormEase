<?php

namespace Database\Factories;

use Illuminate\Database\Eloquent\Factories\Factory;

class RoomFactory extends Factory
{
    public function definition(): array
    {
        return [
            'room_number' => fake()->unique()->bothify('R-###'),
            'capacity' => fake()->numberBetween(1, 4),
            'monthly_rate' => fake()->randomFloat(2, 1500, 5000),
            'status' => fake()->randomElement(['available', 'occupied', 'maintenance']),
        ];
    }
}