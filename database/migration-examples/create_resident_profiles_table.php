<?php
// Example migration: create_resident_profiles_table
// This one shows how to write foreign keys - use this pattern
// for payments, maintenance_requests, and announcements too.
//
// IMPORTANT: this migration must run AFTER create_users_table
// and create_rooms_table, since it references both.

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('resident_profiles', function (Blueprint $table) {
            $table->id('resident_id');

            $table->foreignId('user_id')
                ->unique()
                ->constrained('users', 'user_id')
                ->onDelete('cascade');

            $table->foreignId('room_id')
                ->constrained('rooms', 'room_id')
                ->onDelete('restrict');

            $table->string('bed_number', 10); // e.g. "Bed A", "Bed B"
            $table->string('emergency_contact', 255)->nullable();
            $table->date('move_in_date')->nullable();
            $table->enum('status', ['Active', 'Inactive'])->default('Active');

            // A room can't have two residents claiming the same bed
            $table->unique(['room_id', 'bed_number']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('resident_profiles');
    }
};

/*
 * PATTERN TO FOLLOW FOR THE REMAINING 3 MIGRATIONS
 * (create_payments_table, create_maintenance_requests_table, create_announcements_table):
 *
 * 1. Run: php artisan make:migration create_x_table
 * 2. Open database/schema.sql in this repo, find the matching CREATE TABLE block
 * 3. Translate each SQL column into a Blueprint line, same style as above:
 *      INT              -> $table->integer('...')  or  $table->id('...') for the PK
 *      VARCHAR(n)        -> $table->string('...', n)
 *      DECIMAL(10,2)     -> $table->decimal('...', 10, 2)
 *      DATE              -> $table->date('...')
 *      DATETIME          -> $table->dateTime('...')  or  $table->timestamp('...')
 *      ENUM('a','b')     -> $table->enum('...', ['a', 'b'])
 *      TEXT              -> $table->text('...')
 *      ... FK ...        -> $table->foreignId('...')->constrained('table', 'pk_column')
 *      DEFAULT NULL       -> add ->nullable()
 * 4. Add the matching Schema::dropIfExists(...) in down()
 */
