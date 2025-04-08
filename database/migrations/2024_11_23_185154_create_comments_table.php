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
        Schema::create('comments', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->onDelete('cascade'); // Comment author
            $table->foreignId('post_id')->constrained()->onDelete('cascade'); // Associated post
            $table->text('body'); // Comment content
            $table->foreignId('parent_id')->nullable()->constrained('comments')->onDelete('cascade'); // Parent comment for replies
            $table->boolean('status')->default(true); // Parent comment for replies
            $table->timestamps();
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::dropIfExists('comments');
    }
};
