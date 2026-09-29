<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
       Schema::create('tenant_profiles', function (Blueprint $table) {
    $table->increments('tenant_id');
    $table->unsignedInteger('user_id')->unique();
    $table->unsignedInteger('room_id')->nullable();
    $table->string('bed_number', 50)->nullable();
    $table->string('emergency_contact', 255)->nullable();
    $table->date('move_in_date')->nullable();
    $table->string('status', 50)->default('active');

    $table->foreign('user_id')->references('user_id')->on('users')->cascadeOnDelete();
    $table->foreign('room_id')->references('room_id')->on('rooms')->nullOnDelete();
    });
    }

    public function down(): void
    {
        Schema::dropIfExists('tenant_profiles');
    }
};