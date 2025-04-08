<?php

namespace App\Http\Controllers;

use App\Models\Post;
use Inertia\Inertia;
use Illuminate\Http\Request;
use Illuminate\Auth\MustVerifyEmail;
use Illuminate\Support\Facades\Auth;

class PageController extends Controller
{
    public function test(){
        return Inertia::render('Users/Test');
    }
    // public function showHome(Request $request){
    //     $user = Auth::user();
    //     $posts = Post::all();
        
    //     return Inertia::render('Users/Home', [
    //        'user' => $user,
    //        'posts' => $posts,
    //     ]);
    // }

    // public function showHome(Request $request){
    //     $posts = Post::with([
    //         'comments' => function ($query) {
    //             $query->whereNull('parent_id')->latest()->take(2)->with([
    //                 'replies' => function ($query) {
    //                     $query->latest()->take(2);
    //                 },
    //                 'user'
    //             ]);
    //         },
    //         'user'
    //     ])
    //     ->orderBy('created_at', 'desc')
    //     ->skip($request->input('skip', 0))
    //     ->take(10)
    //     ->get();

    //     return Inertia::render('Users/Home', [
    //         'posts' => $posts,
    //     ]);
    // }

    public function showHome(Request $request)
    {
        $offset = $request->input('offset', 0); // Starting point for fetching
        $limit = 10; // Number of posts to fetch

        // Fetch posts with the latest 2 comments
        // $posts = Post::with(['comments' => function ($query) {
        //     $query->with('user')->latest()->limit(2); // Latest 2 comments with user data
        // }])
        // ->orderBy('created_at', 'desc')
        // ->skip($offset)
        // ->take($limit)
        // ->get();

        // Fetch posts with the latest 2 comments
        $posts = Post::with(['comments' => function ($query) {
            $query->with('user')
                  ->whereNull('parent_id')
                  ->withCount('replies')
                  ->with([
                        'replies' => function($query){
                            $query->withCount('replies')->with('replies');
                        }
                    ])
                //   ->orderBy('created_at', 'desc')
                  ->latest('created_at');
                //   ->take(1);
                //   ->get();
            // ->latest()->limit(3); // Latest 2 comments with user data
            // ->latest(); // Latest 2 comments with user data
        }])
        ->withCount('comments')
        ->orderBy('created_at', 'desc')
        ->skip($offset)
        ->take($limit)
        ->get();

        // Lazy load only the latest comment for each post
        $posts->each(function ($post) {
            $post->setRelation('comments', $post->comments->take(2));
        });

        $auth = Auth::user();

        return inertia('Users/Home', ['posts' => $posts, 
                                                        'isPostcodeVerified' => $auth->isPostcodeVerified()]);
    }

    public function signin(){
        return inertia('SignIn');
    }
    public function signup(){
        // return inertia('SignUp');
         return Inertia::render('SignUp');
    }

    public function postcode(){
        return inertia('PostcodeSearch1');
    }

    public function check(){
        return Inertia::render('CheckPost');
    }

    public function showPosts(Request $request){
        $offset = $request->input('offset', 0); // Starting point for fetching
        $limit = 10; // Number of posts to fetch 

        $posts = Post::with(['comments' => function ($query) {
            $query->with('user')
                  ->whereNull('parent_id')
                  ->withCount(['replies', 'likes'])
                  ->with([
                        'replies' => function($query){
                            $query->withCount('replies')->with('replies');
                        }
                    ])
                    ->latest('created_at');
            }])
            // ->with('likes')
            ->with(['likes' => function($query) {
                $query->with('user')->latest()->take(1);
            }])
            ->withCount(['comments', 'likes'])
            ->orderBy('created_at', 'desc')
            ->skip($offset)
            ->take($limit)
            ->get()
            ->map(function ($post) {
                // Add the user_has_liked attribute using the model's method
                $post->user_has_liked = $post->userHasLiked();
                // $post->load('likes_summary');
                // $post->likes_summary = $post->likes_summary;
                // $post->likes_summary = $post->
                // Format the likes information
                // $latestLike = $post->likes->first();
                // if ($latestLike) {
                //     $othersCount = $post->likes_count - 1;
                //     if ($othersCount > 0) {
                //         $post->likes_summary = $latestLike->user->fullname . " and " . $othersCount . " others";
                //     } else {
                //         $post->likes_summary = $latestLike->user->fullname ;
                //     }
                // } else {
                //     $post->likes_summary = null;
                // }
                return $post;
            });

        // Lazy load only the latest comment for each post
        $posts->each(function ($post) {
            $post->setRelation('comments', $post->comments->take(2));
        });

        // $auth = Auth::user();

        $posts->map(function ($post) {
            $post->likes->take(2)->map(function ($like) {
                $like->user;
                return $like;
            });
            return $post;
        });

        return inertia('Users/Timeline', ['posts' => $posts]);
    }
}
