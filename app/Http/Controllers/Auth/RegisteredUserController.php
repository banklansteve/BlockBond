<?php

namespace App\Http\Controllers\Auth;

use App\Models\User;
use Inertia\Inertia;
use Inertia\Response;
use Illuminate\Http\Request;
use Illuminate\Validation\Rules;
use App\Mail\WelcomeVerification;
use App\Models\ProfileCompletion;
use Illuminate\Support\Facades\URL;
use App\Http\Controllers\Controller;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Mail;
use Illuminate\Http\RedirectResponse;
use Illuminate\Auth\Events\Registered;
use App\Providers\RouteServiceProvider;

class RegisteredUserController extends Controller
{
    /**
     * Display the registration view.
     */
    public function create(): Response
    {
        // return Inertia::render('Auth/Register');
        return Inertia::render('SignUp'); 
    }

    /**
     * Handle an incoming registration request.
     *
     * @throws \Illuminate\Validation\ValidationException
     */
    public function store(Request $request): RedirectResponse
    {
        // dd($request->all());
        $request->validate([
            'first_name' => 'required|string|max:255',
            'last_name' => 'required|string|max:255',
            'email' => 'required|string|lowercase|email|max:255|unique:'.User::class,
            'password' => ['required', 'confirmed', Rules\Password::defaults()],
            'postcode' => 'required|string|max:10'
        ]);

        $response =  Http::get("https://api.postcodes.io/postcodes/{$request->postcode}");

        if ($response->successful()) {
            $data = $response->json();
            $result = $data['result'];
            // dd($data);
           
            $region = $result['region'];
            $postcode_area = $result['outcode'];
            $admin_district = $result['admin_district'];
            $admin_ward = $result['admin_ward'];
            $parliamentary_constituency = $result['parliamentary_constituency'];
            $pfa = $result['pfa'];
        }

        $postcode_district = str_replace(' ', '', substr($request->postcode, 0, 4));

        $user = User::create([
            'first_name' => $request->first_name,
            'last_name' => $request->last_name,
            'email' => $request->email,
            'password' => Hash::make($request->password),
            'postcode' => $request->postcode,
            'region' => $region,
            'postcode_area' => $postcode_area,
            'postcode_district' => $postcode_district,
            'admin_district' => $admin_district,
            'admin_ward' => $admin_ward,
            'pfa' => $pfa,
            'parliamentary_constituency' => $parliamentary_constituency,
        ]);

        $this->setProfileCompletion($user);

        event(new Registered($user));
        
        Auth::login($user);

        // Mail::to($user->email)->send(new WelcomeVerification($user));

        // Send email verification notification
        $user->sendEmailVerificationNotification();

        return redirect()->route('verification.notice');
        // return redirect(RouteServiceProvider::HOME);
    }

    public function setProfileCompletion(User $user){
        $groups = ['postcode', 'contact', 'profile'];
        // postcode is for postcode verification
        // contact group is for Phone number
        // profile is for Bio, profile picture and DOB

        foreach ($groups as $gp) {
            ProfileCompletion::create([
                'user_id' => $user->id,
                'profile_group' => $gp,
                'is_completed' => false,
                'last_reminder_at' => null,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }
    }
}
