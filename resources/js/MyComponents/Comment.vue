<template>
    <div class="flex flex-col space-x-3 py-3">
        <div class="flex items-start space-x-2">
            <!-- Avatar -->
            <template v-if="comment.user && comment.user.profile_photo_path">
                <img :src="comment.avatar" alt="Avatar" class="w-12 h-12 rounded-full object-cover" />
            </template>
            <template v-else>
                <div class="flex items-center justify-center w-12 h-12 rounded-full bg-blue-500 text-white font-bold">
                    <div class="relative inline-flex items-center justify-center w-12 h-12 overflow-hidden bg-primary rounded-full dark:bg-gray-600">
                        <span class="font-medium text-xl text-white dark:text-gray-300 tracking-wide">{{ comment.user && comment.user.initials }}</span>
                    </div>
                </div>
            </template>
            <div class="flex flex-col space-y-3">
                <div class="flex flex-col">
                    <div class="text-base tracking-wide text-blue-900 font-semibold">
                        <Link :href="route('profile.home')">{{ comment.user && comment.user.fullname }}</Link> 
                    </div>
                    <div class="flex items-center space-x-2 text-xs text-gray-500">
                        {{ comment.created }}
                    </div>
                </div>
                <div v-if="truncateComment" class="text-gray-600 leading-6">{{ $filters.truncate(comment.body, 150) }}<button v-if="comment.body.length > 150" @click="truncateComment =! truncateComment" class="text-sm text-blue-700">View More</button></div>
                <div v-else class="text-gray-600 leading-6">{{ comment.body }} <button @click="truncateComment =! truncateComment" class="text-sm text-blue-700">View Less</button></div>
                <div class="w-full flex items-center justify-between">
                    <div class="w-full flex items-center space-x-6">
                        <span class="flex items-center space-x-1 text-gray-500">
                            <Like modelType="comment" :model="comment" :isLiked="comment.userHasLiked" :isMyPost="isMyPost" @comment-like-toggled="updateLikesCount" />
                            <span class="text-sm text-gray-500">{{ comment.likes_count > 0 ? comment.likes_count : '' }}</span>
                            <!-- <span class="text-sm">{{ comment.userHasLiked }}</span> -->
                        </span>
                        <span class="flex items-center space-x-1 text-gray-500">
                            <button class="text-md rounded-full p-3 bg-transparent text-gray-500 hover:text-primary hover:bg-gray-100 hover:scale-105 transition-all duration-300 ease-in-out">
                                <CoCommentBubble />
                            </button>
                            <span class="text-sm text-gray-500">{{ comment.replies_count > 0 ? comment.replies_count : '' }}</span>
                        </span>
                        <button class="text-md rounded-full p-3 bg-transparent text-gray-500 hover:text-primary hover:bg-gray-100 hover:scale-105 transition-all duration-300 ease-in-out">
                            <CoShareAlt/>
                        </button>
                    </div>
                </div>
            </div>
        </div>
    </div>
</template>

<script setup>
import { defineProps, ref, computed } from 'vue'
import { Link, usePage } from '@inertiajs/vue3';
import { CoShareAlt, CoCommentBubble } from '@kalimahapps/vue-icons';
import Like from '@/MyComponents/Like.vue';


const props = defineProps({
    comment: Object,
    index: Number
})

const truncateComment = ref(true)
const page = usePage()
const auth_user = page.props.auth.user

const updateLikesCount = (msg) =>{
    if (msg === 'comment liked') {
        props.comment.likes_count += 1;
        props.comment.userHasLiked = true; // Increment the likes count if liked
    } else if (msg === 'comment unliked') {
        props.comment.likes_count -= 1; // Decrement the likes count if unliked
        props.comment.userHasLiked = false; // Increment the likes count if liked
    }
}

const isMyPost = computed(() => {
    return props.comment.user.id === auth_user.id;
})
</script>