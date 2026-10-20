<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('tenant_profiles', function (Blueprint $table) {
            if (! Schema::hasColumn('tenant_profiles', 'address')) {
                $table->string('address')->nullable();
            }
            if (! Schema::hasColumn('tenant_profiles', 'emergency_contact_name')) {
                $table->string('emergency_contact_name', 100)->nullable();
            }
            if (! Schema::hasColumn('tenant_profiles', 'emergency_contact_relationship')) {
                $table->string('emergency_contact_relationship', 50)->nullable();
            }
            if (! Schema::hasColumn('tenant_profiles', 'emergency_contact_number')) {
                $table->string('emergency_contact_number', 20)->nullable();
            }
        });
    }

    public function down(): void
    {
        Schema::table('tenant_profiles', function (Blueprint $table) {
            $table->dropColumn(['emergency_contact_name', 'emergency_contact_relationship', 'emergency_contact_number']);
        });
    }
};