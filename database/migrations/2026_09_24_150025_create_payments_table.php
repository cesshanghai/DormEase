<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('payments', function (Blueprint $table) {
    $table->increments('payment_id');
    $table->unsignedInteger('tenant_id');
    $table->decimal('amount', 10, 2);
    $table->date('due_date');
    $table->date('payment_date')->nullable();
    $table->string('payment_method', 50)->nullable();
    $table->string('status', 50)->default('pending');
    $table->string('proof_image_url', 255)->nullable();
    $table->string('rejection_reason', 255)->nullable();
    $table->unsignedInteger('recorded_or_verified_by')->nullable();

    $table->foreign('tenant_id')->references('tenant_id')->on('tenant_profiles')->cascadeOnDelete();
    $table->foreign('recorded_or_verified_by')->references('user_id')->on('users')->nullOnDelete();
});
    }

    public function down(): void
    {
        Schema::dropIfExists('payments');
    }
};