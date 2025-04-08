<?php

use Inertia\Inertia;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;
use Illuminate\Foundation\Application;
use App\Http\Controllers\LikeController;
use App\Http\Controllers\PageController;
use App\Http\Controllers\PostController;
use App\Http\Controllers\CommentController;
use App\Http\Controllers\ProfileController;
use App\Http\Controllers\PostcodeController;
use App\Http\Controllers\RegistrationController;
use App\Http\Controllers\Auth\VerifyEmailController;
use App\Http\Controllers\Auth\RegisteredUserController;
use Illuminate\Foundation\Auth\EmailVerificationRequest;
use App\Http\Controllers\Auth\AuthenticatedSessionController;
use App\Http\Controllers\Auth\EmailVerificationPromptController;
use App\Http\Controllers\Auth\EmailVerificationNotificationController;

/*
|--------------------------------------------------------------------------
| Web Routes
|--------------------------------------------------------------------------
|
| Here is where you can register web routes for your application. These
| routes are loaded by the RouteServiceProvider within a group which
| contains the "web" middleware group. Now create something great!
|
*/

// Route::get('/', function () {
//     return Inertia::render('Welcome', [
//         'canLogin' => Route::has('login'),
//         'canRegister' => Route::has('register'),
//         'laravelVersion' => Application::VERSION,
//         'phpVersion' => PHP_VERSION,
//     ]);
// });

Route::get('/dashboard', function () {
    return Inertia::render('Dashboard');
})->middleware(['auth', 'verified'])->name('dashboard');

Route::get('/test', [PageController::class, 'test']);

Route::middleware(['auth', 'verified', 'postcode.verified'])->group(function () {
    Route::get('/check-ver', [PageController::class, 'check']);
});

// Route::middleware('auth')->group(function () {
Route::middleware(['auth', 'verified', 'postcode.hasBeenVerified'])->group(function(){
    Route::get('/verify-postcode', [PostcodeController::class, 'verifyPostcode'])->name('verify.postcode');
});

Route::middleware(['auth', 'verified'])->group(function(){
    Route::get('/verify-postcode', [PostcodeController::class, 'confirmPostcode'])->name('verify.userpostcode');
    Route::post('/verify-user-location', [PostcodeController::class, 'verifyLocation'])->name('verify.location');
    // Route::get('/get-addresses-in-postcode', [PostcodeController::class, 'getAddresses']);
    // Route::get('/get-addresses-in-postcode', [PostcodeController::class, 'ValidatePostcode']);
    Route::get('/verify-location', [PostcodeController::class, 'ValidatePostcode']);
    Route::post('/verify-user-postcode', [PostcodeController::class, 'validateUserPostcode']);
    Route::get('/posts', [PageController::class, 'showPosts'])->name('timeline');
    Route::post('/toggle-like', [LikeController::class, 'toggleLike']);
    
    Route::post('/post-comment/{postId}', [CommentController::class, 'store']);
    
});  

Route::middleware('auth')->group(function () {
    Route::get('/', [PageController::class, 'showHome'])->name('home');
    Route::get('/profile', [ProfileController::class, 'edit'])->name('profile.home');
    Route::patch('/profile', [ProfileController::class, 'update'])->name('profile.update');
    Route::delete('/profile', [ProfileController::class, 'destroy'])->name('profile.destroy');
    Route::post('/new-post', [PostController::class, 'store'])->name('post.store');
    Route::get('/fetch_posts', [PostController::class, 'fetchPosts'])->name('posts.fetch');
});
// Route::get('/signin', [PageController::class, 'signin'])->name('signin');
Route::get('/signup', [RegisteredUserController::class, 'create'])->name('signup');
Route::get('/postcode-search', [PageController::class, 'postcode'])->name('postcode');
// Route::get('/postcodes/autocomplete', [PostcodeController::class, 'autoComplete']);
// Route::get('/postcodes/{selected}/nearest', [PostcodeController::class, 'getNearest']);
// Route::get('/get-postcode-details/{postcode}', [PostcodeController::class, 'getPostcodeDetails']);
// Route::get('/postcode', [PostcodeController::class, 'index'])->name('postcode.index');
Route::get('/postcode/lookup', [PostcodeController::class, 'lookup'])->name('postcode.lookup');
Route::get('/postcode/autocomplete', [PostcodeController::class, 'autocomplete'])->name('postcode.autocomplete');


// Email verification notice route
Route::get('/email/verify', function () {
    return inertia('Auth/VerifyEmail'); // Vue component for verification notice
})->middleware('auth')->name('verification.notice');


// Email verification handler
Route::get('/email/verify/{id}/{hash}', function (EmailVerificationRequest $request) {
    $request->fulfill(); // Mark email as verified
    return redirect('/dashboard'); // Redirect after successful verification
})->middleware(['auth', 'signed'])->name('verification.verify');


// Resend email verification link
Route::post('/email/verification-notification', function (Request $request) {
    $request->user()->sendEmailVerificationNotification();
    return back()->with('status', 'Verification link sent!');
})->middleware(['auth', 'throttle:6,1'])->name('verification.resend');


require __DIR__.'/auth.php';

Route::get('/login', [AuthenticatedSessionController::class, 'create'])->name('signin');
Route::post('/login', [AuthenticatedSessionController::class, 'store'])->name('login');
