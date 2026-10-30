<?php

namespace Database\Seeders;

use App\Models\User;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\Hash;

class DatabaseSeeder extends Seeder
{
    public function run(): void
    {
        // Create the first admin only. Once any admin exists, do nothing, so
        // username/password changes made from the dashboard are never overwritten.
        if (User::where('role', 'admin')->exists()) {
            return;
        }

        User::create([
            'username'       => 'admin',
            'password_hash'  => Hash::make(env('ADMIN_INITIAL_PASSWORD', 'password123')),
            'role'           => 'admin',
            'position'       => 'Administrator',
            'full_name'      => 'Admin',
            'contact_number' => '0000000000',
        ]);
    }
}