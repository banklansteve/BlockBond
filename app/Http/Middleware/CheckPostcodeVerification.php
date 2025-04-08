<?php

namespace App\Http\Middleware;

use App\Models\ProfileCompletion;
use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Symfony\Component\HttpFoundation\Response;

class CheckPostcodeVerification
{
    /**
     * Handle an incoming request.
     *
     * @param  \Closure(\Illuminate\Http\Request): (\Symfony\Component\HttpFoundation\Response)  $next
     */
    public function handle(Request $request, Closure $next): Response
    {
        $user = Auth::user();
        $missingPostcode = ProfileCompletion::where('user_id', $user->id)
            ->where('profile_group', 'postcode')
            ->where('is_completed', false)
            ->exists();

        if ($missingPostcode) {
            // return redirect()->route('profile.complete')->with('error', 'Please verify your postcode to continue.');
            return back()->with('error', 'Please verify your postcode to continue.');
        }

        return $next($request);
    }
}
