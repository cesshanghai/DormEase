<?php
// Example migration: create_users_table
// After running `php artisan make:migration create_users_table`,
// replace the generated file's contents with this.

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('users', function (Blueprint $table) {
            $table->id('user_id');
            $table->string('username', 50)->unique();
            $table->string('password_hash', 255);
            $table->enum('role', ['Administrator', 'Staff', 'Resident']);
            $table->enum('position', ['Front Desk', 'Caretaker', 'Maintenance'])->nullable(); // Staff only
            $table->string('full_name', 150);
            $table->string('contact_number', 20)->nullable();
            $table->boolean('is_first_login')->default(true); // forces password change on first login
            $table->enum('status', ['Active', 'Inactive'])->default('Active');
            $table->timestamp('created_at')->useCurrent();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('users');
    }
};
