<?php

namespace App\Http\Controllers;

use App\Models\Like;
use App\Models\Post;
use App\Models\Comment;
use Illuminate\Http\Request;

class LikeController extends Controller
{
    public function toggleLike(Request $request)
    {
        $type = $request->type;
        $id = $request->model;
        // dd($type);
        if($type  === 'post'){
            $post = Post::findOrFail($id);
            $like = Like::where(['user_id'=> auth()->id(), 'likeable_id' => $id, 'likeable_type' => 'App\Models\Post'])->first();
            if($like){
                $like->delete();
                return response()->json(['message' => 'post unliked']);
            }else{
                Like::create(['user_id'=> auth()->id(), 'likeable_id' => $id, 'likeable_type' => 'App\Models\Post']);
                // Recalculate the likes summary
                $post->load('likes');
                
                return response()->json(['message' => 'post liked', 'likes_summary' => $post->likes_summary]);
            }
        }else {
            $comment = Comment::findOrFail($id);
            $like = Like::where(['user_id'=> auth()->id(), 'likeable_id' => $id, 'likeable_type' => 'App\Models\Comment'])->first();
            if($like){
                $like->delete();
                return response()->json(['message' => 'comment unliked']);
            }else{
                Like::create(['user_id'=> auth()->id(), 'likeable_id' => $id, 'likeable_type' => 'App\Models\Comment']);
                $comment->load('likes');
                return response()->json(['message' => 'comment liked']);
            }
        }
    }

    
    public function likePost(Post $post)
    {
        $like = $post->likes()->where('user_id', auth()->id())->first();

        if ($like) {
            // Unlike if already liked
            $like->delete();
            return response()->json(['status' => 'unliked']);
        } else {
            // Add a new like
            $post->likes()->create(['user_id' => auth()->id()]);
            return response()->json(['status' => 'liked']);
        }
    }

    public function likeComment(Comment $comment)
    {
        $like = $comment->likes()->where('user_id', auth()->id())->first();

        if ($like) {
            $like->delete();
            return response()->json(['status' => 'unliked']);
        } else {
            $comment->likes()->create(['user_id' => auth()->id()]);
            return response()->json(['status' => 'liked']);
        }
    }

}
