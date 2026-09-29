<?php

namespace Database\Seeders;

use App\Models\User;
use Illuminate\Database\Seeder;

class DatabaseSeeder extends Seeder
{
    /**
     * Seed the application's database.
     */
    public function run(): void
    {
        // Admin account only
        User::create([
            'username' => 'admin',
            'password_hash' => 'password123',
            'role' => 'admin',
            'position' => 'Administrator',
            'full_name' => 'Admin',
            'contact_number' => '0000000000',
        ]);
    }
}