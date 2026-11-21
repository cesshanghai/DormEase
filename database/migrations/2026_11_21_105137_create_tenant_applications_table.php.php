<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('tenant_applications', function (Blueprint $table) {
            $table->increments('application_id');
            $table->string('reference', 20)->unique();

            // Tenant Information Sheet (same fields as the printed contract)
            $table->string('last_name', 100);
            $table->string('first_name', 100);
            $table->string('middle_name', 100)->nullable();
            $table->string('gender', 20);
            $table->date('birth_date');
            $table->string('mobile_number', 20);
            $table->string('email')->nullable();
            $table->string('address', 255);
            $table->string('father_name', 150)->nullable();
            $table->string('father_contact', 20)->nullable();
            $table->string('mother_maiden_name', 150)->nullable();
            $table->string('mother_contact', 20)->nullable();
            $table->text('medical_conditions')->nullable();
            $table->string('course', 150)->nullable();
            $table->string('school', 150)->nullable();

            // Room the applicant wants, and the deposit the admin sets on approval
            $table->unsignedInteger('room_id')->nullable();
            $table->decimal('deposit', 10, 2)->nullable();

            // Review
            $table->string('status', 20)->default('pending'); // pending, approved, rejected
            $table->text('admin_remarks')->nullable();
            $table->unsignedInteger('reviewed_by')->nullable();
            $table->dateTime('reviewed_at')->nullable();
            $table->unsignedInteger('tenant_id')->nullable(); // set when approval creates the tenant

            $table->timestamps();

            $table->index('status');
            $table->foreign('room_id')->references('room_id')->on('rooms')->nullOnDelete();
            $table->foreign('reviewed_by')->references('user_id')->on('users')->nullOnDelete();
            $table->foreign('tenant_id')->references('tenant_id')->on('tenant_profiles')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('tenant_applications');
    }
};
