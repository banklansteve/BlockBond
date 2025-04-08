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
        Schema::table('users', function (Blueprint $table) {
            $table->string('uuid')->after('id');
            $table->string('first_name')->after('uuid');
            $table->string('last_name')->after('first_name');
            $table->string('gender')->after('last_name')->nullable();
            $table->date('dob')->after('gender')->nullable();
            $table->foreignId('location_id')->constrained()->nullable()->cascadeOnDelete();
            $table->string('phone')->after('location_id')->nullable();
            $table->string('bio')->after('phone')->nullable();
            // $table->foreignId('user_status_id')->constrained('user_status')->after('bio')->default(1)->cascadeOnDelete();
            $table->string('profile_photo_path')->nullable()->after('bio');
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            //
        });
    }
};
