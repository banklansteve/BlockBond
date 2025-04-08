<template>
    <div class="animate__animated animate__fadeIn">
        <div class="bg-white shadow-lg p-4 rounded-lg mb-4 w-full mx-auto">
            <div class="w-full flex justify-between items-center border-b border-gray-100 py-1">
                <div class="text-sm">Trending in Christmas Party</div>
                <div class="flex space-x-3 items-center">
                    <div class="relative" ref="menuContainer">
                        <button @click="toggleMenu" class="p-2 rounded-full hover:bg-gray-100">
                            <CaOverflowMenuVertical class="text-2xl text-primary" />
                        </button>
                        
                        <Transition class="animate__animated animate__fadeInDown z-10">
                            <div v-if="postMenuIsOpen" class="absolute left-0 mt-2 md:w-48 sm:w-62 bg-white rounded-lg shadow-lg overflow-hidden z-10">
                                <div class="py-1">
                                    <button @click="report" class="w-full text-left px-4 py-2 text-sm text-gray-700 hover:bg-gray-100 hover:text-gray-900">
                                        Report
                                    </button>
                                    <button @click="bookmark" class="w-full text-left px-4 py-2 text-sm text-gray-700 hover:bg-gray-100 hover:text-gray-900">
                                        Bookmark
                                    </button>
                                    <button @click="share" class="w-full text-left px-4 py-2 text-sm text-gray-700 hover:bg-gray-100 hover:text-gray-900">
                                        Share
                                    </button>
                                    <button @click="update" class="w-full text-left px-4 py-2 text-sm text-gray-700 hover:bg-gray-100 hover:text-gray-900">
                                        Update
                                    </button>
                                    <button @click="deletePost" class="w-full text-left px-4 py-2 text-sm text-red-600 hover:bg-red-100 hover:text-red-900">
                                        Delete
                                    </button>
                                </div>
                            </div>
                        </Transition>
                    </div>

                    <!-- close button -->
                    <button @click="removePost" class="bg-transparent rounded-full hover:bg-red-500 hover:text-white text-center transition-all duration-300 ease-in-out p-3">
                        <CdClose class="text-2xl text-primary" /> 
                    </button>
                </div>
            </div>
            <div class="flex flex-col space-x-3 py-3">
                <div class="flex items-start space-x-2">
                    <!-- Avatar -->
                    <template v-if="post.user && post.user.profile_photo_path">
                        <img :src="post.avatar" alt="Avatar" class="w-12 h-12 rounded-full object-cover" />
                    </template>
                    <template v-else>
                        <div class="flex items-center justify-center w-12 h-12 rounded-full bg-blue-500 text-white font-bold">
                            <div class="relative inline-flex items-center justify-center w-12 h-12 overflow-hidden bg-primary rounded-full dark:bg-gray-600">
                                <span class="font-medium text-xl text-white dark:text-gray-300 tracking-wide">{{ post.user && post.user.initials }}</span>
                            </div>
                        </div>
                    </template>
                    <div class="flex flex-col space-y-1">
                        <div class="flex flex-col">
                            <div class="text-base tracking-wide text-blue-900 font-semibold">
                                <Link :href="route('profile.home')">{{ post.user && post.user.fullname }}</Link> 
                            </div>
                            <div class="flex items-center space-x-2 text-xs text-gray-500">
                                <div class="flex items-center space-x-1"><span class="pr-1"><FlLocation/></span> {{ post.user && post.user.admin_ward }}, {{ post.user && post.user.admin_district }}</div>
                                <span class="text-[2rem]">&middot;</span>
                                <div class="">
                                    {{ post.created }}
                                </div>
                            </div>
                        </div>
                        <div class="text-gray-600 leading-6">{{ post.body }}</div>
                        <div class="w-full flex items-center justify-between py-1" :class="{ 'border-b border-gray-200': post.comments.length > 0 }">
                            <div class="w-full flex items-center space-x-6">
                                <span class="flex items-center space-x-1 text-gray-500">
                                    <Like modelType="post" :model="post" :isLiked="post.user_has_liked" :isMyPost="isMyPost" @post-like-toggled="updateLikesCount" />
                                    <span class="text-sm text-gray-500">{{ post.likes_count > 0 ? post.likes_count : '' }}</span>
                                    <!-- <span class="text-sm">liked ? {{ post.user_has_liked }}</span> -->
                                </span>
                                <span class="flex items-center space-x-1 text-gray-500">
                                    <button @click="openCommentTextField = !openCommentTextField" class="text-md rounded-full p-3 bg-transparent text-gray-500 hover:text-primary hover:bg-gray-100 hover:scale-105 transition-all duration-300 ease-in-out">
                                        <CoCommentBubble />
                                    </button>
                                    <span class="text-sm text-gray-500">{{ post.comments_count > 0 ? post.comments_count : '' }}</span>
                                </span>
                                <button class="text-md rounded-full p-3 bg-transparent text-gray-500 hover:text-primary hover:bg-gray-100 hover:scale-105 transition-all duration-300 ease-in-out">
                                    <CoShareAlt/>
                                </button>
                            </div>
                            <div class="text-sm text-gray-500 whitespace-nowrap ml-auto">
                            <span v-if="post.likes_summary" class="text-xs text-gray-500">&#128077;</span> {{ post.likes_summary }}
                            <!-- <div class="text-xs text-gray-500" v-for="like in post.likes" :key="like.id">{{ like }}</div> -->
                            <!-- <pre class="bg-white p-3 rounded-md shadow-inner text-sm overflow-auto">{{ JSON.stringify(post, null, 3) }}</pre> -->
                            </div>
                        </div>
                        <template v-if="openCommentTextField">
                            <TextField v-model="postContent" :post="post.id" :user="auth_user" userAvatar="/images/avatar.jpg" placeholder="Write a comment..." @submitComment="postComment" />
                        </template>
                            <div class="" v-if="post.comments && post.comments.length > 0" >
                            <div v-for="(comment, index) in post.comments" :key="index">
                                <Comment :comment="comment" :index="index"/>
                            </div>
                        </div>
                    </div>
                <div>
            </div>
        </div>
        </div>
        </div>
    </div>
</template>

<script setup>
import { defineEmits, ref, onMounted, onUnmounted, computed } from 'vue';
import { CdClose, CaOverflowMenuVertical, FlLocation, CoShareAlt, CoCommentBubble, McShareForwardLine } from '@kalimahapps/vue-icons';
import { Link, usePage } from '@inertiajs/vue3';
import Comment from '@/MyComponents/Comment.vue';
import Like from '@/MyComponents/Like.vue';
import TextField from '@/MyComponents/TextFieldInput.vue';

const props = defineProps( {
    post: Object,
    index: Number,
})

const menuOptions = ref([
    {path: '/bookmark-post', text: "Bookmark"},
    {path: '/bookmark-post', text: "Pin"},
    {path: '/bookmark-post', text: "Report"},
    {path: '/bookmark-post', text: "Follow"},
])

// states
const emit = defineEmits(['removedPost'])
const postMenuIsOpen = ref(false)
const postContent = ref("");
const openCommentTextField = ref(false)

const page = usePage()
const auth_user = page.props.auth.user

// methods
const removePost = () => {
    emit('removedPost', props.index)
}

const isOpen = ref(false);
const menuContainer = ref(null);

const toggleMenu = () => {
  isOpen.value = !isOpen.value;
};

const closeMenu = (event) => {
  if (menuContainer.value && !menuContainer.value.contains(event.target)) {
    isOpen.value = false;
  }
};

onMounted(() => {
  document.addEventListener('click', closeMenu);
});

onUnmounted(() => {
  document.removeEventListener('click', closeMenu);
});

const report = () => {
  // Implement report functionality
  isOpen.value = false;
};

const bookmark = () => {
  // Implement bookmark functionality
  isOpen.value = false;
};

const share = () => {
  // Implement share functionality
  isOpen.value = false;
};

const update = () => {
  // Implement update functionality
  isOpen.value = false;
};

const deletePost = () => {
  // Implement delete functionality
  isOpen.value = false;
};

const isMyPost = computed(() => {
    return props.post.user.id === auth_user.id;
})

const updateLikesCount = (res) =>{
    // console.log(msg)
    console.log(res)
    props.post.likes_summary = res.likes_summary
    if (res.message === 'post liked') {
        props.post.likes_count += 1; // Increment the likes count if liked
        props.post.user_has_liked = true;
        // props.post.likes_summary = res.likes_summary
    } else if(res.message === 'post unliked'){
        props.post.likes_count -= 1; // Decrement the likes count if unliked
        props.post.user_has_liked = false;
        // props.post.likes_summary = res.likes_summary
    }
}

const postComment = (newComment) => {
    openCommentTextField.value = false;
    console.log(newComment)
    props.post.comments = [newComment, ...props.post.comments].slice(0, 2);
    // props.post.comments.push(newComment);
};

</script>