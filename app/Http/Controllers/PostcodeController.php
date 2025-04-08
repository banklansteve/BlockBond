<?php

namespace App\Http\Controllers;

use Inertia\Inertia;
use Illuminate\Http\Request;
use App\Models\ProfileCompletion;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Session;
use Illuminate\Support\Facades\Redirect;
use JustSteveKing\LaravelPostcodes\Service\PostcodeService;

class PostcodeController extends Controller
{
    // public function autoComplete(Request $request)
    // {
    //     $query = $request->input('query');
    //     $response = Http::get("https://api.postcodes.io/postcodes?query={$query}");

    //     return response()->json($response->json(), $response->status());
    // }

    public function getNearest($selected)
    {
        // $query = $request->input('query');
        $response = Http::get("https://api.postcodes.io/postcodes/{$selected}/nearest");
        
        return response()->json($response->json(), $response->status());
    }
    
    public function getPostcodeDetails($postcode){
        $response = Http::get("https://api.postcodes.io/postcodes/{$postcode}");
        return response()->json($response->json(), $response->status());
    }

    public function lookup(Request $request)
    {
        // $client = new Client();
            $response =  Http::get("https://api.postcodes.io/postcodes/{$request->postcode}");
            $data = json_decode($response->getBody(), true);

            // Fetch nearby postcodes
            $nearbyResponse =  Http::get("https://api.postcodes.io/postcodes/{$request->postcode}/nearest");
            $nearbyData = json_decode($nearbyResponse->getBody(), true);

            $result = $data['result'];
            $result['nearby'] = $nearbyData['result'];

            return response()->json($result);
    }

    public function autocomplete(Request $request)
    {
        // $client = new Client();
        $query = $request->input('query');
        $response = Http::get("https://api.postcodes.io/postcodes/{$query}/autocomplete");
        $data = json_decode($response->getBody(), true);

        return response()->json($data['result']);
    }

    public function verifyPostcode(){
        return Inertia::render('Users/VerifyPostcode');
    }

    public function verifyLocation(Request $request){
        $user = Auth::user();
        
        // Get user's postcode from database
        $pst = $user->postcode_area; // Assuming `postcode` is a column in the user table
        $service = resolve(PostcodeService::class);
        $pcs = $service->nearestOutwardCodesForGivenLngAndLat($request->longitude, $request->latitude);
        $list = [];
        foreach ($pcs as $pc) {
            if($pc->outcode === $pst){
                $list[] = $pc->outcode;
            }
        }
       
        if(in_array($pst, $list)){
            $profile_completion = ProfileCompletion::where(['user_id' => $user->id, 'profile_group' => 'postcode'])->first();
            $profile_completion->update([
                'user_id' => $user->id,
                'profile_group' => 'postcode',
                'is_completed' => true,
                'updated_at' => now()
            ]);
            // return redirect()->route('home');
            return Inertia::render('Users/Home');
            // return response()->json(['message' => 'updated']);
        }else{
            return response()->json(['message' => 'not updated']);
        }
    }

    private function getPostcodeFromCoordinates($latitude, $longitude)
    {
        $postcode = Http::get("https://api.postcodes.io/postcodes?lon={$longitude}&lat={$latitude}");
        
        return $postcode;
    }

     public function getNearestPostcode($latitude, $longitude){
        $response = Http::get("https://api.postcodes.io/postcodes", [
            'lon' => $longitude,
            'lat' => $latitude,
        ]);

        if ($response->successful()) {
            $data = $response->json(); // Parse the JSON response

            if (isset($data['result']) && count($data['result']) > 0) {
                // return $data['result'][0]['postcode']; // Return the nearest postcode
                return $data['result']; // Return the nearest postcode
            }
        }

        return null;
     }

     function getNearestPostcodeOpenCage($latitude, $longitude)
    {
        $apiKey = env('OPENCAGE_API_KEY'); // Save your OpenCage API key in the .env file

        // Make the API request
        $response = Http::get('https://api.opencagedata.com/geocode/v1/json', [
            'q' => $latitude,$longitude, // Coordinates (latitude,longitude)
            'key' => $apiKey,              // Your OpenCage API key
            'countrycode' => 'GB',         // Restrict results to the UK
            'limit' => 1,                  // Limit to 1 result
            'no_annotations' => 1          // Remove unnecessary metadata
        ]);

        // Check if the API call was successful
        if ($response->successful()) {
            $data = $response->json();

            // Extract the postcode from the response
            if (isset($data['results']) && count($data['results']) > 0) {
                foreach ($data['results'][0]['components'] as $key => $value) {
                    if ($key === 'postcode') {
                        return $value; // Return the postcode
                    }
                }
            }
        }

        return null; // Return null if no postcode is found or an error occurs
    }

    public function getAddresses(Request $request){
        $postcode = $request->input('query');
        $apiKey = env('GETADDRESS_API_KEY'); 
        $response = Http::get("https://api.getaddress.io/find/{$postcode}", [
            'api-key' => $apiKey,
            'expand' => true // Optional: Includes more detailed address information
        ]);
    
        // Check if the API call was successful
        if ($response->successful()) {
            $data = $response->json();
    
            // Return the list of addresses
            if (isset($data['addresses']) && count($data['addresses']) > 0) {
                return $data['addresses']; // List of addresses
            }
        }
    
        return null;
    }

    public function ValidatePostcode(Request $request){
        $service = resolve(PostcodeService::class);
        $postcode = $request->input('query');
        $nearest = $service->nearest($postcode);
        return response()->json($nearest, 200);
    }

    public function confirmPostcode(){
        return Inertia::render('Users/VerifyUserPostcode');
    }

    public function validateUserPostcode(Request $request){
        $user = Auth::user();
        $postcode = $user->postcode;
        $postcode_area = $user->postcode_area;
        $service = resolve(PostcodeService::class);
        $outwardCodes = $service->nearestOutwardCodesForGivenLngAndLat(
            $request->longitude,
            $request->latitude
        );
        $list = [];
        foreach ($outwardCodes as $pc) {
            $list[] = $pc->outcode;
        }
        if(in_array($postcode_area, $list)){
            $profile_completion = ProfileCompletion::where(['user_id' => $user->id, 'profile_group'=> 'postcode', 'is_completed' => false])->first();
            if($profile_completion){
                $profile_completion->update([
                    'user_id' => $user->id,
                    'profile_group' => 'postcode',
                    'is_completed' => true,
                    'updated_at' => now()
                ]);

                Session::flash('message', 'Your postcode has been verified successfully.');
                // return redirect()->route('home');
                return response()->json([
                    'success' => true,
                    'redirect' => route('home')
                ]);
                // return Inertia::render('Users/Home');
            }else{
                return response()->json([
                    'success' => false,
                    'message' => 'Failed to verify postcode.',
                ], 400);
            }
            // dd('your post code has been verified successfully');
        }else{
            return response()->json([
                'success' => false,
                'message' => 'Failed to verify postcode. Please check your postcode and try again.',
            ], 400);
        }
        // $list = [];
        // foreach ($nearest as $pc) {
        //     if($pc->outcode === $postcode){
        //         $list[] = $pc->outcode;
        //     }
        // }
       
        // if(in_array($postcode, $list)){
        //     $profile_completion = ProfileCompletion::where(['user_id' => $user->id, 'profile_group' => 'postcode'])->first();
        //     $profile_completion->update([
        //         'user_id' => $user->id,
        //         'profile_group' => 'postcode',
        //         'is_completed' => true,
        //         'updated_at' => now()
        //     ]);
        //     // return redirect()->route('home');
        //     return Inertia::render('Users/Home');
        //     // return response()->json(['message' => 'updated']);
        // }else{
        //     return response()->json(['message' => 'not updated']);
        // }
    }
}
