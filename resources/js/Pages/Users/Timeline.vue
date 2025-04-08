<template>
    <GenLayout>
        <div class="min-h-screen w-full md:w-5/6 mx-auto flex px-0 items-start">
            <!-- Mobile Menu -->
            <MobileMenu />

            <!-- Left Sidebar -->
            <LeftSidebar :isDesktop="isDesktop" class="hidden lg:block lg:top-0 lg:sticky flex-none"/>

            <!-- Main Content -->
            <main class="flex-1 min-h-screen p-4 mx-0 w-full">
                <h1 class="text-2xl font-bold mb-6 text-center mx-auto">Sticky Text area here</h1>
                
                <div class="w-full">
                    <template v-if="posts.length > 0">
                        <div v-for="(post, index) in posts" :key="post.id">
                            <Post :post="post" :index="index" @removedPost="handleRemovePost"/>
                        </div>
                    </template>
                    <template v-else>
                        <div class="bg-white rounded-lg shadow-lg p-4 text-sm">
                            There are no posts yet. Be the first to create one.
                        </div>
                    </template>
                </div>
            </main>

            <!-- Right Sidebar -->
            <RightSidebar :isDesktop="isDesktop" class="hidden lg:block lg:top-0 lg:sticky flex-none" />
        </div>
    </GenLayout>
</template>

<script setup>
import { computed, ref } from 'vue';
import GenLayout from '@/Layouts/GenLayout.vue';
import MobileMenu from '@/MyComponents/MobileMenu.vue';
import LeftSidebar from '@/MyComponents/LeftSidebar.vue';
import RightSidebar from '@/MyComponents/RightSidebar.vue';
import Post from '@/MyComponents/Post1.vue';

const props = defineProps({
    posts: Array
})


// states
// Store the current window width
  const windowWidth = ref(window.innerWidth);

// Compute if the device is large (desktop/tablet)
  const isDesktop = computed(() => windowWidth.value >= 1024);

  // Create a local reactive copy of the posts array
const posts = ref([...props.posts]);

//   methods
const handleRemovePost = (index) => {
    if (index >= 0 && index < posts.value.length) {
        posts.value.splice(index, 1);
     } 
    console.log('index of post to remove', index)
}

</script>