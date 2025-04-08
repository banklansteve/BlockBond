<?php

namespace App\Http\Controllers;

use Inertia\Inertia;
use Illuminate\Http\Request;

class RegistrationController extends Controller
{
    public function register(){
        return Inertia::render('SignUp'); 
    }

    public function store(Request $request){
        
    }
}
