<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class ProfileCompletion extends Model
{
    use HasFactory;

    protected $table = 'profile_completions';

    protected $fillable = ['user_id', 'profile_group', 'is_completed'];

    public function user(){
        return $this->belongsTo(User::class);
    }
}
