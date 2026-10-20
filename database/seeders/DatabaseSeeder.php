<?php

namespace Database\Seeders;

use App\Models\User;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\Hash;

class DatabaseSeeder extends Seeder
{
    public function run(): void
    {
        // Admin account only
        User::updateOrCreate(
            ['username' => 'admin'],
            [
                'password_hash' => Hash::make('password123'),
                'role' => 'admin',
                'position' => 'Administrator',
                'full_name' => 'Admin',
                'contact_number' => '0000000000',
            ],
        );
    }
}