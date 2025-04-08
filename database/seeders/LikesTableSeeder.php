<?php

namespace Database\Seeders;

use App\Models\Like;
use Illuminate\Database\Seeder;
use Illuminate\Database\Console\Seeds\WithoutModelEvents;

class LikesTableSeeder extends Seeder
{
    /**
     * Run the database seeds.
     */
    public function run(): void
    {
        // $likes = [];

        // Generate 500 likes (adjust the number as needed)
        for ($i = 0; $i < 500; $i++) {
            Like::create([
                'user_id' => rand(1, 20), // Random user ID between 1 and 20
                'likeable_id' => rand(1,424), // Random ID for posts or comments
                'likeable_type' => rand(1, 2) === 1 ? 'App\\Models\\Post' : 'App\\Models\\Comment', // Random type
            ]);
            // $likes[] = [
            //     'user_id' => rand(1, 20), // Random user ID between 1 and 20
            //     'likeable_id' => rand(1, 424), // Random ID for posts or comments (1-50 posts + 51-150 comments)
            //     'likeable_type' => rand(1, 2) === 1 ? 'App\\Models\\Post' : 'App\\Models\\Comment', // Random type
            //     'created_at' => now(),
            //     'updated_at' => now(),
            // ];
        }
    }
}
