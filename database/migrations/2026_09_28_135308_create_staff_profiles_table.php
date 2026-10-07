<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasColumn('maintenance_requests', 'priority')) {
            Schema::table('maintenance_requests', function (Blueprint $table) {
                $table->enum('priority', ['urgent', 'routine'])->default('routine')->after('category');
            });
        }

        if (! Schema::hasColumn('maintenance_requests', 'reported_by')) {
            Schema::table('maintenance_requests', function (Blueprint $table) {
                $table->string('reported_by', 100)->nullable()->after('room_id');
            });
        }

        Schema::table('maintenance_requests', function (Blueprint $table) {
            $table->unsignedInteger('tenant_id')->nullable()->change();
        });
    }

    public function down(): void
    {
        Schema::table('maintenance_requests', function (Blueprint $table) {
            if (Schema::hasColumn('maintenance_requests', 'priority')) {
                $table->dropColumn('priority');
            }
            if (Schema::hasColumn('maintenance_requests', 'reported_by')) {
                $table->dropColumn('reported_by');
            }
        });
    }
};