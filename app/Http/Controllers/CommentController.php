<?php

namespace App\Http\Controllers;

use App\Models\Post;
use Inertia\Inertia;
use App\Models\Comment;
use Illuminate\Http\Request;

class CommentController extends Controller
{
    public function store(Request $request, $id)
    {
        $validated = $request->validate([
            'body' => 'required|string|max:1000',
            'parent_id' => 'nullable|exists:comments,id',
        ]);

        $user_id = auth()->id();

        $comment = Comment::create([
            'user_id' => $user_id,
            'post_id' => $id,
            'body' => $validated['body'],
            'parent_id' => $validated['parent_id'] ?? null,
        ]);

        // $comment->fresh();
        $comment->load('user');

        return response()->json($comment, 201);
    }

    public function index($postId)
    {
        $comments = Comment::where('post_id', $postId)
            ->whereNull('parent_id')
            ->with('replies')
            ->get();

        return response()->json($comments);
    }

    public function loadComments(Post $post, Request $request)
    {
        $comments = $post->comments()
            ->whereNull('parent_id')
            ->latest()
            ->skip($request->input('skip', 0))
            ->take(5)
            ->with([
                'replies' => function ($query) {
                    $query->latest()->take(2);
                },
                'user'
            ])
            ->get();

        return Inertia::render('User/Home', [
            'comments' => $comments,
        ]);
    }

    public function loadReplies(Comment $comment, Request $request)
    {
        $replies = $comment->replies()
            ->latest()
            ->skip($request->input('skip', 0))
            ->take(5)
            ->with('user')
            ->get();

        return Inertia::render('User/Home', [
            'replies' => $replies,
        ]);
    }

    public function fetchReplies($commentId)
    {
        $replies = Comment::find($commentId)
            ->replies()
            ->with('user')
            ->get();

        return inertia('Users/Home', ['replies' => $replies]);
    }
}
