<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('tenant_applications', function (Blueprint $table) {
            // The login the applicant chooses on the form. The password is stored hashed.
            $table->string('username', 50)->nullable()->after('email');
            $table->string('password_hash')->nullable()->after('username');
        });
    }

    public function down(): void
    {
        Schema::table('tenant_applications', function (Blueprint $table) {
            $table->dropColumn(['username', 'password_hash']);
        });
    }
};