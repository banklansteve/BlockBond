<?php

namespace App\Http\Controllers;

use App\Events\NewPost;
use App\Models\Post;
use Inertia\Inertia;
use Illuminate\Http\Request;
use App\Http\Requests\PostRequest;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Redirect;

class PostController extends Controller
{
    public function showTimeline(Request $request){
        $posts = Post::all();

        return Inertia::render('Users/Home', [
            'posts' => $posts
         ]);
    }

    public function store(PostRequest $request){
        $validatedData = $request->validated();
        $user = Auth::id();

        // $post = Post::create([
        //     'body' => $validatedData['body'],
        //     'user_id' => $user,
        // ]);

        $post = new Post;
        $post->body =  $validatedData['body'];
        $post->user_id = $user;
        $post->save();

        broadcast(new NewPost($post))->toOthers();

        $post->load('user');
        
        return Inertia::render('Users/Home', [
            'newPost' => $post,
        ]);
    }

    public function fetchPosts(Request $request)
    {
        $offset = $request->input('offset', 0); // Starting point for fetching
        $limit = 5; // Number of posts to fetch

        // Fetch posts with the latest 2 comments
        $posts = Post::with(['comments' => function ($query) {
            // $query->with('user')->latest()->limit(2); // Latest 2 comments with user data
            $query->with('user')
                  ->withCount('replies')
                  ->with([
                        'replies' => function($query){
                            $query->withCount(['replies', 'likes'])->with('replies');
                        }
                    ])
            ->latest()->limit(2); // Latest 2 comments with user data
        }])
        ->withCount(['comments', 'likes'])
        ->orderBy('created_at', 'desc')
        ->skip($offset)
        ->take($limit)
        ->get();

        // return response()->json(['posts' => $posts]);
        return response()->json([
            'posts' => $posts,
        ]);

        // return inertia('Users/Home', ['posts' => $posts]);
        // return Inertia::render('Users/Home', ['props' => $posts]);
        
    }

    
}
