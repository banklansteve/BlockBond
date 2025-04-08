<script setup>

defineProps({
    message: {
        type: String,
    },
});
</script>

<template>
    <div v-show="message">
        <div class="w-full max-w-md mx-auto p-4 bg-red-100 border-l-4 border-red-500 text-red-700 rounded-lg shadow-lg mt-4">
            <div class="flex items-center">
            
                <span class="font-medium text-sm">{{message}}</span>
            </div>
        </div>
    </div>
</template>
