<template>
    <!-- <div class="min-h-screen flex flex-col sm:justify-center items-center pt-6 sm:pt-0 bg-gray-100"></div> -->
    <div class="min-h-screen w-full lg:w-1/3 mx-auto flex flex-col items-center justify-center px-2 sm:pt-0">
        <div>
            <Link href="/">
                <h1 class="text-4xl tracking-wide text-primary font-sans">BlockBond</h1>
            </Link>
        </div>
        <div class="w-full md:max-w-md mt-6 px-3 py-4 bg-white overflow-hidden sm:rounded-lg md:shadow-lg">
            <slot />
        </div>
    </div>
  </template>
  
  <script setup>
  import { Link } from '@inertiajs/vue3';
  // This component doesn't require any reactive state or props for now.
  // It simply provides a responsive layout structure.
  </script>
  
  <style scoped>
  /* Scoped styling can go here if needed */
  </style>
  