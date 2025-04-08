<?php

namespace App\Models;

use App\Models\Post;
use App\Models\User;
use Illuminate\Support\Facades\Auth;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Factories\HasFactory;

class Comment extends Model
{
    use HasFactory;

    protected $fillable = ['user_id', 'post_id', 'body', 'parent_id'];

    protected $with = ['user', 'likes'];

    protected $appends = ['created', 'userHasLiked'];

    public function user()
    {
        return $this->belongsTo(User::class);
    }

    /**
     * Relationship: A comment belongs to a post.
     */
    public function post()
    {
        return $this->belongsTo(Post::class);
    }

    /**
     * Relationship: A comment can have many replies.
     */
    public function replies()
    {
        return $this->hasMany(Comment::class, 'parent_id')->with('replies');
    }

    /**
     * Relationship: A comment may belong to a parent comment.
     */
    public function parent()
    {
        return $this->belongsTo(Comment::class, 'parent_id');
    }

    public function getCreatedAttribute(){
        return $this->created_at->diffForHumans();
    }

    // Count replies
    public function repliesCount()
    {
        return $this->replies()->count();
    }

    public function likes()
    {
        return $this->morphMany(Like::class, 'likeable');
    }

    public function getuserHasLikedAttribute()
    {
        return $this->likes()->where('user_id', Auth::id())->exists();
    }
}
