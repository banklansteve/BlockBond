<template>
    <div class="w-full px-4 py-5 bg-white rounded-lg shadow-md mb-6">
        <div class="flex items-start justify-between">
            <div class="flex items-start space-x-3">
                <!-- Avatar -->
                <template v-if="post.user && post.user.profile_photo_path">
                    <img :src="post.avatar" alt="Avatar" class="w-12 h-12 rounded-full object-cover" />
                </template>
                <template v-else>
                    <div class="rounded-full overflow-hidden w-8 h-8">
                        <div class="relative inline-flex items-center justify-center w-8 h-8 overflow-hidden bg-primary rounded-full dark:bg-gray-600">
                            <span class="font-medium text-sm text-white dark:text-gray-300">{{ post.user && post.user.initials }}</span>
                        </div>
                    </div>
                </template>
                <!-- Name and Date -->
            <div>
                <p class="text-base text-gray-600">{{ post.user && post.user.fullname }}</p>
                <p class="text-gray-400 text-xs">{{ post.created }}</p>
            </div>
            </div>
            <!-- 3-Dot Menu -->
            <div class="relative">
                <button @click="toggleMenu" class="text-gray-500 hover:text-gray-800 focus:outline-none">
                    <CaOverflowMenuVertical class="text-gray-600 text-lg"/>
                </button>
                
                <!-- Dropdown Menu -->
                <transition name="slide-up">
                    <div v-if="menuOpen" class="absolute right-0 mt-2 w-40 bg-white border border-gray-200 rounded-lg shadow-lg z-10" >
                        <ul>
                            <li v-for="option in menuOptions" :key="option" class="px-4 py-2 hover:bg-gray-100 hover:text-primary hover:font-semibold text-gray-500 text-sm cursor-pointer" @click="menuAction(option)">
                                {{ option.text }}
                            </li>
                        </ul>
                    </div>
                </transition>
            </div>
        </div>

    <!-- Content (Images/GIFs and Text) -->
        <div class="mt-4">
        <!-- Images/GIFs -->
        <div v-if="post.images && post.images.length" class="grid grid-cols-2 gap-2">
                <img v-for="(image, index) in post.images" :key="index" :src="image" alt="Post Media" class="w-full h-40 object-cover rounded-lg" />
        </div>
        <!-- Text -->
        <p class="mt-2 text-gray-700 leading-6">{{ post.body }}</p>
        </div>

    <!-- Footer Row -->
        <div class="w-full mt-4 flex items-center justify-between border-t pt-3">
        <!-- Like, Comment, Share -->
            <div class="px-4 w-full flex justify-between sm:space-x-12 sm:justify-start items-center text-gray-500">
                <button class="flex items-center space-x-2 hover:text-blue-500">
                    <FlThumbLike class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                <!-- <span>Like</span> -->
                </button>
                <button class="flex items-center space-x-2 hover:text-blue-500" @click="toggleCommentInput">
                    <CdComment class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                <span class="text-gray text-sm">{{ post.comments_count || "" }}</span>
                </button>
                <button class="flex items-center space-x-2 hover:text-blue-500">
                    <CaShare class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                <!-- <span>Share</span> -->
                </button>
                <button class="flex items-center space-x-2 hover:text-blue-500">
                    <ClEditPencil02 class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                <!-- <span>Share</span> -->
                </button>
                <button class="flex items-center space-x-2 hover:text-blue-500">
                    <McDelete3Line class="text-gray-500 text-md hover:text-primary ease-in-out duration-400 transform transition-transform duration-200 hover:scale-110" />
                <!-- <span>Share</span> -->
                </button>
            </div>
            <!-- Likes Summary -->
            <p class="text-sm text-gray-500">{{ post.likesSummary }}</p>
        </div>

            <!-- comments here -->
         <div class="w-full mt-6">
            <div v-if="showCommentTextField" class="mt-4 p-4 bg-white rounded-lg shadow-md">
                <div class="flex space-x-4">
                    <img v-if="auth_user.profile_photo_path" :src="auth_user.profile_photo_path" alt="Avatar" class="w-12 h-12 rounded-full object-cover" />
                    <div v-else class="rounded-full overflow-hidden w-8 h-8">
                        <div class="relative inline-flex items-center justify-center w-8 h-8 overflow-hidden bg-primary rounded-full dark:bg-gray-600">
                            <span class="font-medium text-sm text-white dark:text-gray-300">{{ auth_user.initials }}</span>
                        </div>
                    </div>
                    <div class="w-full">
                        <textarea v-model="commentForm.body" rows="2" placeholder="Write a comment..."
                            class="w-full p-2 border border-gray-200 bg-white rounded-lg resize-none focus:ring-2 focus:ring-primary_var transition" ></textarea>
                        <div class="flex space-x-6 mt-3">
                            <div class="w-full flex justify-between sm:space-x-12 sm:justify-start items-center text-gray-500">
                                <button @click="addEmoji" class="hover:text-gray-700">
                                    <BsEmojiGrin class="text-gray-400 text-md" />
                                </button>
                                <button @click="addGif" class="hover:text-gray-700">
                                    <BsFiletypeGif class="text-gray-400 text-md" />
                                </button>
                                <label for="file-upload" class="cursor-pointer hover:text-gray-700">
                                    <BxImages class="text-gray-400 text-md" />
                                </label>
                                <input id="file-upload" type="file" class="hidden" @change="handleFileUpload"/>
                            </div>
                        </div>
                        <div class="mt-4 text-center" v-if="showSubmitComment">
                            <button @click.prevent="submitComment"
                                class="bg-primary text-white shadow hover:bg-primary_var rounded-lg px-6 w-full md:w-1/2 md:px-8 py-2 transition-all duration-300 hover:opacity-90 focus:outline-none">
                                Submit Comment
                            </button>
                        </div>
                    </div>
                </div>
            </div>
            <div>
                <PostComments :comments="post.comments" />
            </div>
            <!-- <div v-for="comment in post.comments" :key="comment.id">
                <PostComment :comment="comment"/>
            </div> -->
         </div>
        <div>
        </div>
    </div>
</template>


<script setup>
import { CaOverflowMenuVertical, FlThumbLike, CdComment, CaShare, ClEditPencil02, McDelete3Line, BsEmojiGrin, BsFiletypeGif, BxImages } from '@kalimahapps/vue-icons';
import { ref, computed } from 'vue';
import { usePage, useForm } from '@inertiajs/vue3';
// import PostComment from '@/Components/Comment.vue'; 
import PostComments from './PostComments.vue';

const props = defineProps({
    post: Object,
})

const page = usePage()
const auth_user = page.props.auth.user 

const ownedComment = (comment) => {
    if(auth_user.id === comment.user.id){
        return true
    }else{
        return false
    }
}

const commentForm = useForm({
    body: ''
})

const addEmoji = () => {
    commentForm.body += "😊";
};
  
  // Add GIF (placeholder logic for now)
  const addGif = () => {
    commentForm.body += "GIF";
  };

  const submitComment = () => {
    console.log(commentForm.body)
  }

const showSubmitComment = computed(() => commentForm.body.trim()); 

const menuOpen = ref(false); // Controls the dropdown menu visibility

const menuOptions = ref([
    {path: '/bookmark-post', text: "Bookmark"},
    {path: '/bookmark-post', text: "Pin"},
    {path: '/bookmark-post', text: "Report"},
    {path: '/bookmark-post', text: "Follow"},
])

const toggleMenu = () => {
  menuOpen.value = !menuOpen.value;
};

const menuAction = (action) => {
  console.log(`Action selected: ${action}`);
  menuOpen.value = false; // Close menu after selection
};

// State
const showCommentTextField = ref(false); // To toggle the input visibility
const newComment = ref("");
const commentsVisibleCount = ref(2);

const emit = defineEmits(['show-comment-input'])

const toggleCommentInput = () =>{
    showCommentTextField.value = !showCommentTextField.value
}
</script>

<style scoped>
    /* Slide-up transition styles */
.slide-up-enter-active,
.slide-up-leave-active {
    transition: all 0.3s ease-out;
}

.slide-up-enter-from,
.slide-up-leave-to {
  opacity: 0;
  transform: translateY(10px); /* Starts slightly below */
}

.slide-up-leave-from,
.slide-up-enter-to {
  opacity: 1;
  transform: translateY(0); /* Ends at its original position */
}
</style>