<?php

namespace Database\Seeders;

use App\Models\Post;
use App\Models\Comment;
use Illuminate\Database\Seeder;
use Illuminate\Database\Console\Seeds\WithoutModelEvents;

class CommentSeeder extends Seeder
{
    /**
     * Run the database seeds.
     */
    public function run(): void
    {
         // Ensure there are some posts available
         $posts = Post::factory(10)->create();

         foreach ($posts as $post) {
            // Create 5 top-level comments for each post
            $topLevelComments = Comment::factory(10)->create(['post_id' => $post->id]);

            foreach ($topLevelComments as $comment) {
                // Create 3 replies for each top-level comment
                Comment::factory(3)->reply($comment->id)->create([
                    'post_id' => $post->id, // Ensure replies belong to the same post
                ]);
            }
        }
    }
}
