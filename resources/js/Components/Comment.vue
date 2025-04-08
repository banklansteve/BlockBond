<template>
    <div class="mt-7 w-full ml-5">
        <!-- Comment Input (Hidden by Default) -->
        <div class="flex items-start justify-between">
            <div class="flex items-start space-x-3">
                <!-- Avatar -->
                <div>
                    <template v-if="comment.user.profile_photo_path">
                        <img :src="comment.user.profile_photo_path" alt="Avatar" class="w-12 h-12 rounded-full object-cover" />
                    </template>
                    <template v-else>
                        <div class="rounded-full overflow-hidden w-8 h-8">
                            <div class="relative inline-flex items-center justify-center w-8 h-8 overflow-hidden bg-primary rounded-full dark:bg-gray-600">
                                <span class="font-medium text-sm text-white dark:text-gray-300">{{ comment.user.initials }}</span>
                            </div>
                        </div>
                    </template>
                </div>
                <div>
                    <div>
                        <p class="text-base text-gray-600">{{ comment.user.fullname }}</p>
                        <p class="text-gray-400 text-xs">{{ comment.created }}</p>
                    </div>

                    <!-- Content (Images/GIFs and Text) -->
                    <div class="mt-2">
                        <div v-if="comment.images && comment.images.length" class="grid grid-cols-2 gap-2">
                                <img v-for="(image, index) in comment.images" :key="index" :src="image" alt="Post Media" class="w-full h-40 object-cover rounded-lg" />
                        </div>
                        <p class=" text-gray-700 leading-6">{{ comment.body }}</p>
                        <div class="flex items-center justify-between pt-3">
                            <div class="px-4 w-full flex justify-between sm:space-x-12 sm:justify-start items-center text-gray-500">
                                <button class="flex items-center space-x-2 hover:text-blue-500">
                                    <FlThumbLike class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                                </button>
                                <button class="flex items-center space-x-2 hover:text-blue-500" @click="toggleCommentInput">
                                    <CdComment class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                                    <span class="text-gray-400 text-sm">{{ comment.replies_count || "" }}</span>
                                </button>
                                <button class="flex items-center space-x-2 hover:text-blue-500">
                                    <ClEditPencil02 class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                                </button>
                                <button class="flex items-center space-x-2 hover:text-blue-500">
                                    <McDelete3Line class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                                </button>
                            </div>
                        </div>
                    </div>
                </div>
            </div>
        </div>


   

    </div>
</template>

<script setup>
import { FlThumbLike, CdComment, CaShare, ClEditPencil02, McDelete3Line } from '@kalimahapps/vue-icons';
    const props = defineProps({
        comment: Object
    })
</script>