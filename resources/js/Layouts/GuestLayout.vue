<script setup>
import ApplicationLogo from '@/Components/ApplicationLogo.vue';
import { Link } from '@inertiajs/vue3';
</script>

<template>
    <div class="w-full mx-auto min-h-screen flex flex-col sm:justify-center items-center pt-6 sm:pt-0 bg-white">
        <div class="pt-8">
             <div class="text-primary leading-snug text-5xl tracking-wide text-shadow-md font-sans font-bold">BlockBond</div>
        </div>

        <div
            class="w-full mx-auto p-4 bg-white shadow-md overflow-hidden sm:rounded-lg"
        >
            <slot />
        </div>
    </div>
</template>
