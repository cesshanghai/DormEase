<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
       Schema::create('staff_profiles', function (Blueprint $table) {
    $table->id('staff_id');
    $table->foreignId('user_id')->unique()->constrained('users', 'user_id')->cascadeOnDelete();
    $table->string('position', 50);
    $table->enum('status', ['active', 'inactive'])->default('active');
    $table->date('hired_date')->nullable();
    $table->timestamps();
});
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::dropIfExists('staff_profiles');
    }
};
