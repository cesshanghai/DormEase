<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('rooms', function (Blueprint $table) {
    $table->increments('room_id');
    $table->string('room_number', 50)->unique();
    $table->unsignedInteger('capacity');
    $table->decimal('monthly_rate', 10, 2);
    $table->string('status', 50)->default('available');
}     );
    }

    public function down(): void
    {
        Schema::dropIfExists('rooms');
    }
};