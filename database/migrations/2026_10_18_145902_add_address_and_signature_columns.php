<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasColumn('tenant_profiles', 'address')) {
            Schema::table('tenant_profiles', function (Blueprint $table) {
                $table->string('address')->nullable();
            });
        }

        if (! Schema::hasColumn('payments', 'tenant_signature')) {
            Schema::table('payments', function (Blueprint $table) {
                $table->longText('tenant_signature')->nullable();
            });
        }
    }

    public function down(): void
    {
        Schema::table('tenant_profiles', fn (Blueprint $t) => $t->dropColumn('address'));
        Schema::table('payments', fn (Blueprint $t) => $t->dropColumn('tenant_signature'));
    }
};