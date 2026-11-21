<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('payments', function (Blueprint $table) {
            // rent | electricity | water. Every existing payment stays "rent".
            $table->string('type', 20)->default('rent')->after('tenant_id');
            // e.g. "Electricity - Room 2 - November 2026" (used for utility bills)
            $table->string('description', 150)->nullable()->after('type');

            $table->index('type');
        });
    }

    public function down(): void
    {
        Schema::table('payments', function (Blueprint $table) {
            $table->dropIndex(['type']);
            $table->dropColumn(['type', 'description']);
        });
    }
};