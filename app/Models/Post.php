<?php

namespace App\Models;

use Carbon\Carbon;
use App\Models\Comment;
use Illuminate\Support\Str;
use Illuminate\Support\Facades\Auth;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;

class Post extends Model
{
    use HasFactory;

    protected $fillable = ['body', 'user_id'];

    protected $with = ['user', 'likes'];
    protected $appends = ['created', 'likes_summary'];

    protected static function boot() {
        parent::boot();

        static::creating(function ($user) {
            $user->uuid = Str::uuid();
        });

        static::addGlobalScope('order', function (Builder $builder) {
            $builder->orderBy('created_at', 'desc');
        });
    }

    public function user(){
        return $this->belongsTo('App\Models\User');
    }
    

    public function comments()
    {
        return $this->hasMany(Comment::class)->whereNull('parent_id')->with('replies');
    }

    public function likes()
    {
        return $this->morphMany(Like::class, 'likeable');
    }

    public function userHasLiked()
    {
        return $this->likes()->where('user_id', Auth::id())->exists();
    }

    // Accessor for `likes_summary`
    public function getLikesSummaryAttribute()
    {
        $latestLike = $this->likes->first(); // Assuming likes are ordered descending
        if ($latestLike) {
            $othersCount = $this->likes->count() - 1;
            if ($othersCount > 0) {
                return $latestLike->user->fullname . " and " . $othersCount . " others";
            } else {
                return $latestLike->user->fullname;
            }
        }

        return null;
    }
}
