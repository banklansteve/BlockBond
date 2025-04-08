<?php

namespace App\Models;

use Carbon\Carbon;
use Illuminate\Support\Str;
use Laravel\Sanctum\HasApiTokens;
use App\Notifications\VerifyEmail;
use Illuminate\Notifications\Notifiable;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Contracts\Auth\MustVerifyEmail;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Foundation\Auth\User as Authenticatable;

class User extends Authenticatable implements MustVerifyEmail
{
    use HasApiTokens, HasFactory, Notifiable;

    /**
     * The attributes that are mass assignable.
     *
     * @var array<int, string>
     */
    protected $fillable = [
        'first_name',
        'last_name',
        'gender',
        'location_id',
        'dob',
        'phone',
        'bio',
        'email',
        'password',
        'profile_photo_path', 'postcode', 'region', 'postcode_area', 'postcode_district', 'admin_district', 'admin_ward', 'pfa','parliamentary_constituency' 
    ];

    /**
     * The attributes that should be hidden for serialization.
     *
     * @var array<int, string>
     */
    protected $hidden = [
        'password',
        'remember_token',
    ];

    /**
     * The attributes that should be cast.
     *
     * @var array<string, string>
     */
    protected $casts = [
        'email_verified_at' => 'datetime',
        'password' => 'hashed',
    ];

    protected $appends = ['initials', 'fullname', 'joined'];

    protected static function boot() {
        parent::boot();
    
        static::creating(function ($user) {
            $user->uuid = Str::uuid();
        });

        static::addGlobalScope('order', function (Builder $builder) {
            $builder->orderBy('created_at', 'desc');
        });
    }

    public function sendEmailVerificationNotification()
    {
        $this->notify(new VerifyEmail);
    }

    public function getInitialsAttribute(){
        $firstname = $this->first_name;
        $lastname = $this->last_name;
        $fni = substr($firstname, 0,1);
        $lni = substr($lastname, 0,1);
        return $fni.''.$lni;
    }

    public function getFullnameAttribute(){
        return $this->first_name.' '.$this->last_name;
    }

    public function getJoinedAttribute(){
        return $this->created_at->diffForHumans();
    }

    public function posts(){
        return $this->hasMany('App\Models\Post');
    }

    public function comments(){
        return $this->hasMany('App\Models\Comment');
    }

    public function profile_completions(){
        return $this->hasMany('App\Models\ProfileCompletion');
    }

    public function isPostcodeVerified(){
        $confirm = ProfileCompletion::where(['user_id' => $this->id, 'profile_group' => 'postcode', 'is_completed' => true])->exists();
        return $confirm;
    }

    //for tracking user's likes
    public function likes()
    {
        return $this->hasMany(Like::class);
    }
}
