<?php

namespace Database\Factories;

use Illuminate\Database\Eloquent\Factories\Factory;

class UserFactory extends Factory
{
    public function definition(): array
    {
        return [
            'username' => fake()->unique()->userName(),
            'password_hash' => 'password', // auto-hashed dahil sa 'hashed' cast
            'role' => 'tenant',
            'position' => null,
            'full_name' => fake()->name(),
            'contact_number' => fake()->numerify('09#########'),
        ];
    }

    public function admin(): static
    {
        return $this->state(fn () => [
            'role' => 'admin',
            'position' => 'Dorm Manager',
        ]);
    }

    public function staff(): static
    {
        return $this->state(fn () => [
            'role' => 'staff',
            'position' => 'Maintenance',
        ]);
    }
}