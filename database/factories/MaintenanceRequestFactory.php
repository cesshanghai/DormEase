<?php

namespace Database\Factories;

use App\Models\Room;
use App\Models\TenantProfile;
use Illuminate\Database\Eloquent\Factories\Factory;

class MaintenanceRequestFactory extends Factory
{
    public function definition(): array
    {
        return [
            'tenant_id' => TenantProfile::factory(),
            'room_id' => Room::factory(),
            'category' => fake()->randomElement(['plumbing', 'electrical', 'furniture', 'cleaning']),
            'ai_suggested_category' => null,
            'description' => fake()->sentence(10),
            'photo_url' => null,
            'status' => fake()->randomElement(['pending', 'in_progress', 'resolved']),
            'assigned_to' => null,
            'resolved_at' => null,
        ];
    }
}