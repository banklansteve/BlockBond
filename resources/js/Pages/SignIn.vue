<template>
    <GuestLayout>
      <div class="flex items-center justify-center">
        <div class="w-full sm-only:h-screen sm:rounded-none sm:p-6 md:rounded-lg bg-white p-2">
          <h2 class="text-2xl font-semibold text-primary_var text-center">Sign In</h2>
          <InputError class="mt-2" :message="form.errors.email" />
          <!-- Form -->
          <form @submit.prevent="submit" class="mt-6 space-y-6">
            <!-- Email Address -->
            <div>
                <label for="email" class="block text-sm font-medium text-gray-700">Email address</label>
                <input
                  id="email"
                  type="email"
                  v-model="form.email"
                  class="mt-1 block w-full px-4 py-2 border border-gray-300 rounded-md shadow-sm focus:ring-primary_var focus:border-primary_var sm:text-sm"
                  placeholder="Enter your email"
                  required />
                  <!-- <InputError class="mt-2" :message="form.errors.email" /> -->
            </div>
    
            <!-- Password -->
            <div>
              <label for="password" class="block text-sm font-medium text-gray-700">Password</label>
              <input
                id="password"
                type="password"
                v-model="form.password"
                class="mt-1 block w-full px-4 py-2 border border-gray-300 rounded-md shadow-sm focus:ring-primary_var focus:border-primary_var sm:text-sm"
                placeholder="Enter your password"
                required
              />
              <!-- <InputError class="mt-2" :message="form.errors.password" /> -->
            </div>
    
            <!-- Remember Me and Forgot Password -->
            <div class="flex items-center justify-between">
              <label class="flex items-center text-sm text-gray-700">
                <input
                  type="checkbox"
                  v-model="form.remember"
                  class="h-4 w-4 text-primary_var border-gray-300 rounded focus:ring-primary_var"
                />
                <span class="ml-2">Remember for 30 days</span>
              </label>
              <Link
                    v-if="canResetPassword"
                    :href="route('password.request')"
                    class="underline text-sm text-gray-600 hover:text-gray-900 rounded-md focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500"
                >
                Forgot password?
            </Link>
            </div>
    
            <!-- Submit Button -->
            <button
              type="submit" :class="{ 'opacity-25': form.processing }" :disabled="form.processing"
              class="w-full py-3 px-4 bg-primary_var text-white font-semibold rounded-md shadow hover:bg-primary transition-colors"
            >
              Sign in
            </button>
          </form>
    
          <!-- Divider -->
          <div class="relative my-6">
            <div class="absolute inset-0 flex items-center">
              <div class="w-full border-t border-gray-300"></div>
            </div>
            <div class="relative flex justify-center text-sm">
              <span class="bg-white px-2 text-gray-500">Or</span>
            </div>
          </div>
    
          <!-- Google Sign-in -->
          <button
            type="button"
            class="w-full py-3 px-4 flex items-center justify-center bg-white border border-gray-300 text-gray-800 font-medium rounded-md shadow-sm hover:bg-gray-100 transition"
            @click="loginWithGoogle"
          >
          <span>
              <svg xmlns="http://www.w3.org/2000/svg" x="0px" y="0px" width="100" height="100" viewBox="0 0 48 48" class="w-5 h-5">
                  <path fill="#FFC107" d="M43.611,20.083H42V20H24v8h11.303c-1.649,4.657-6.08,8-11.303,8c-6.627,0-12-5.373-12-12c0-6.627,5.373-12,12-12c3.059,0,5.842,1.154,7.961,3.039l5.657-5.657C34.046,6.053,29.268,4,24,4C12.955,4,4,12.955,4,24c0,11.045,8.955,20,20,20c11.045,0,20-8.955,20-20C44,22.659,43.862,21.35,43.611,20.083z"></path><path fill="#FF3D00" d="M6.306,14.691l6.571,4.819C14.655,15.108,18.961,12,24,12c3.059,0,5.842,1.154,7.961,3.039l5.657-5.657C34.046,6.053,29.268,4,24,4C16.318,4,9.656,8.337,6.306,14.691z"></path><path fill="#4CAF50" d="M24,44c5.166,0,9.86-1.977,13.409-5.192l-6.19-5.238C29.211,35.091,26.715,36,24,36c-5.202,0-9.619-3.317-11.283-7.946l-6.522,5.025C9.505,39.556,16.227,44,24,44z"></path><path fill="#1976D2" d="M43.611,20.083H42V20H24v8h11.303c-0.792,2.237-2.231,4.166-4.087,5.571c0.001-0.001,0.002-0.001,0.003-0.002l6.19,5.238C36.971,39.205,44,34,44,24C44,22.659,43.862,21.35,43.611,20.083z"></path>
              </svg>
          </span>
          
          <span class="ml-3">Sign in with Google</span> 
          </button>
    
          <!-- Sign Up Link -->
          <p class="mt-6 text-center text-sm text-gray-600">
            Don't have an account?
            <Link :href="route('signup')" class="text-primary_var font-medium hover:underline">Register</Link>
          </p>
        </div>
      </div>
    </GuestLayout>
  </template>
  
  <script setup>
  import { Link, useForm } from "@inertiajs/vue3";
  import GuestLayout from "@/Layouts/MyGuestLayout.vue";
  import InputError from "@/Components/InputError.vue";
  
  
  const form = useForm({
    email: "",
    password: "",
    remember: false,
  });

  defineProps({
    canResetPassword: {
        type: Boolean,
    },
    status: {
        type: String,
    },
    errors: {
        type: Object,
    },
});
  
  const loginWithGoogle = () => {
    console.log("Login with Google clicked");
  };
  
  const submit = () => {
      form.post(route('login'), {
          onFinish: () => form.reset('password'),
      });
  };
 
  </script>
  
  
  