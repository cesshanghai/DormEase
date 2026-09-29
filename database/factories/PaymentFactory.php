<?php

namespace Database\Factories;

use App\Models\TenantProfile;
use Illuminate\Database\Eloquent\Factories\Factory;

class PaymentFactory extends Factory
{
    public function definition(): array
    {
        return [
            'tenant_id' => TenantProfile::factory(),
            'amount' => fake()->randomFloat(2, 1500, 5000),
            'due_date' => fake()->dateTimeBetween('now', '+1 month'),
            'payment_date' => null,
            'payment_method' => fake()->randomElement(['cash', 'gcash', 'bank']),
            'status' => 'pending',
            'proof_image_url' => null,
            'rejection_reason' => null,
            'recorded_or_verified_by' => null,
        ];
    }
}