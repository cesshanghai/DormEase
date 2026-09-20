<?php
// Example migration: create_rooms_table
// After running `php artisan make:migration create_rooms_table`,
// replace the generated file's contents with this.

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('rooms', function (Blueprint $table) {
            $table->id('room_id');
            $table->string('room_number', 20)->unique(); // e.g. "Room 204" - never floor/wing
            $table->integer('capacity'); // total bed spaces
            $table->decimal('monthly_rate', 10, 2); // per bed space
            $table->enum('status', ['Occupied', 'Vacant'])->default('Vacant');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('rooms');
    }
};
