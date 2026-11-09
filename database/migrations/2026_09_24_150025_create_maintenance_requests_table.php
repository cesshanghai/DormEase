<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('maintenance_requests', function (Blueprint $table) {
    $table->increments('request_id');
    $table->unsignedInteger('tenant_id')->nullable();
    $table->unsignedInteger('room_id');
    $table->string('category', 100)->nullable();
    $table->string('ai_suggested_category', 100)->nullable();
    $table->text('description');
    $table->string('photo_url', 255)->nullable();
    $table->string('status', 50)->default('pending');
    $table->unsignedInteger('assigned_to')->nullable();
    $table->dateTime('created_at')->useCurrent();
    $table->dateTime('resolved_at')->nullable();

    $table->foreign('tenant_id')->references('tenant_id')->on('tenant_profiles')->cascadeOnDelete();
    $table->foreign('room_id')->references('room_id')->on('rooms')->cascadeOnDelete();
    $table->foreign('assigned_to')->references('user_id')->on('users')->nullOnDelete();
});
    }

    public function down(): void
    {
        Schema::dropIfExists('maintenance_requests');
    }
};
