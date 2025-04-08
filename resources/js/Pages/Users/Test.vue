<template>
    <GenLayout>
        <div class="min-h-screen w-full md:w-5/6 mx-auto flex px-0 items-start">
                <div class="flex justify-center items-center w-full">
                    <div class="bg-white border border-gray-100 rounded-lg shadow-2xl p-4">
                        <div class="text-lg text-gray-600">This is the test page</div>

                        <div class="mt-8 p-3">
                            <button @click="toggleLike" class="relative focus:outline-none">
                                <span class="sr-only">{{ isLiked ? 'Unlike' : 'Like' }}</span>
                                <div class="relative">
                                <BsHeart 
                                    :class="[
                                    'w-8 h-8 transition-opacity duration-300 ease-in-out',
                                    isLiked ? 'opacity-0' : 'opacity-100'
                                    ]"
                                />
                                <BsHeartFill 
                                    :class="[
                                    'w-8 h-8 absolute top-0 left-0 transition-all duration-300 ease-in-out',
                                    isLiked ? 'opacity-100 scale-110 text-purple-800' : 'opacity-0 scale-50 text-gray-400'
                                    ]"
                                />
                                </div>
                            </button>
                        </div>
                    </div>
                </div>
        </div>
    </GenLayout>
        
</template>

<script setup>
import GenLayout from '@/Layouts/GenLayout.vue';
import { ref } from 'vue';
import { BsHeartFill, BsHeart } from '@kalimahapps/vue-icons';

const isLiked = ref(false); // Tracks whether the post is liked or not
const isAnimating = ref(false); // Tracks the animation state

const toggleLike = () => {
  isLiked.value = !isLiked.value;
};
</script>

<style scoped>
   @keyframes bubble {
  0% {
    transform: translate(0, 0) scale(var(--scale, 1)); /* Start at the center */
    opacity: 1;
  }
  100% {
    transform: translate(var(--x), var(--y)) scale(var(--scale, 1.5)); /* Move outward */
    opacity: 0;
  }
}


/* Apply the animation to bubbles */
.animate-bubble {
  animation: bubble 0.6s ease-out forwards;
}

</style>