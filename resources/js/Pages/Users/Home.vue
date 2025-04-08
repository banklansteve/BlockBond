<template>
    <GenLayout>
        <div class="flex flex-col lg:flex-row min-h-screen mx-auto px-2">
        <!-- Mobile: Icons for Sidebar Links -->
        <div class="lg:hidden flex justify-between p-4 bg-white shadow-md">
            <div class="flex w-full justify-between items-center">
                <Link href="/"><BxHomeAlt2 class="text-primary md:text-2xl"/></Link>
                <Link href="/"><LuMessageSquare class="text-primary md:text-2xl" /></Link>
                <Link href="/"><CaEventSchedule class="text-primary md:text-2xl" /></Link>
                <Link href="/"><HeOutlineMarketStall class="text-primary md:text-2xl" /></Link>
                <Link href="/"><MdNotificationsNone class="text-primary md:text-2xl" /></Link>
                <Link href="/"><ClSettings class="text-primary md:text-2xl" /></Link>
                <Link href="/"><HeOutlineCommunityMeeting class="text-primary md:text-2xl" /></Link>
            </div>
        </div>
    
        <!-- Sidebar for Large Screens -->
        <aside v-if="isDesktop" class="lg:w-1/4 w-full lg:h-screen bg-white p-2 shadow-md">
            <ul class="">
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8 text-base leading-relaxed"><BxHomeAlt2 class="md:text-2xl"/><span>Home</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8 text-base leading-relaxed"><LuMessageSquare class="md:text-2xl" /><span>Messages</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8 text-base leading-relaxed"><MdNotificationsNone class="md:text-2xl" /><span>Notifications</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8 text-base leading-relaxed"><CaEventSchedule class="md:text-2xl" /><span>Community Events</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8 text-base leading-relaxed"><HeOutlineMarketStall class="md:text-2xl" /><span>Marketplace</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8 text-base leading-relaxed"><IoOutlineBusiness class="md:text-2xl" /><span>Local Businesses & Services</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8 text-base leading-relaxed"><HeOutlineCommunityMeeting class="md:text-2xl" /><span>Communities</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8 text-base leading-relaxed"><ClSettings class="md:text-2xl" /><span>Settings</span></Link></li>
               
            </ul>
        </aside>
    
        <!-- Main Content -->
        <main :class="{'lg:ml-1/4': isDesktop}" class="flex-1 p-4 w-full">
          <div v-if="$page.props.flash.message" class="relative bg-green-100 p-4 rounded-lg shadow-lg mb-3">
              <div class="text-sm text-green-800 tracking-wide">{{ $page.props.flash.message }}</div>
              <div class="absolute z-10 right-2 top-2">
                  <button @click="closeFlashMsg" class="bg-transparent rounded-full pa-3 hover:scale-110 transform transition-transform duration-300 focus:outline-none">
                    <CaCloseOutline class="text-red-700 text-2xl" />
                  </button>
              </div>
          </div>
          <!-- <div class="relative bg-emerald-200 p-4 rounded-lg shadow-lg mb-3">
              <div class="text-sm text-green-900 tracking-wide">Your postcode has now been verified. Thank you</div>
              <div class="absolute z-10 right-2 top-2">
                <button class="bg-transparent rounded-full pa-3 hover:scale-110 transform transition-transform duration-300 focus:outline-none">
                  <CaCloseOutline class="text-red-700 text-2xl" />
                </button>
              </div>
          </div> -->
            <!-- <div v-if="flash.message" class="bg-green-100 text-green-800 p-4 rounded">
              {{ flash.message }}
            </div> -->
            <!-- <template v-if="props.success">
                <div class="bg-green-100 text-green-700 text-sm border-transparent z-10 rounded-lg shadow-lg p-4">{{ props.message }}</div>
            </template> -->
            <div class="bg-white p-3 rounded-lg shadow-lg w-full" :class="{'bg-blue-100 p-3 rounded-lg shadow-lg w-full text-blue-900 text-base':!isPostcodeVerified}">
              <template v-if="isPostcodeVerified">
                <TextField3 @post-created="handlenewPost" placeholder="Share your thoughts" />
              </template>
              <template v-else>
                  <div class="w-full p-4 flex flex-col">
                    Please verify your postcode to post comments and engage with contents
                  </div>
                  <div class="w-full p-3 mx-auto text-center">
                    <Link :href="route('verify.userpostcode')" class="px-6 py-2.5 rounded-full bg-primary text-white shadow-md text-sm hover:bg-primary_var hover:shadow-xl transition-all ease-in-out duration-300">Verify Postcode</Link>
                  </div>
              </template>
            </div>
            <div class="mt-5 w-full">
              <div class="mx-auto w-full">
                <div v-if="posts && posts.length > 0"> 
                    <div v-for="post in posts" :key="post" class="">
                        <Post :post="post" />
                    </div>
                </div>
                <div v-else class="prose prose-lg text-base leading-relaxed text-gray-600">There are no posts to view for now</div>
                <!-- {{ posts }} -->
              
              </div>
            </div>
        </main>

         <!-- Sidebar for Large Screens -->
         <aside v-if="isDesktop" class="lg:w-1/4 w-full lg:h-screen bg-white p-2 shadow-md">
            <ul class="">
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><BxHomeAlt2 class="md:text-2xl"/><span>Home</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><LuMessageSquare class="md:text-2xl" /><span>Messages</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><MdNotificationsNone class="md:text-2xl" /><span>Notifications</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><HeOutlineCommunityMeeting class="md:text-2xl" /><span>Communities</span></Link></li>
                <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><ClSettings class="md:text-2xl" /><span>Settings</span></Link></li>
            </ul>
        </aside>
    
        <!-- Mobile Sidebar (When Button Clicked) -->
        <div v-if="openSidebar && !isDesktop" class="fixed top-0 left-0 z-10 bg-white w-1/3 h-full p-4 shadow-md transition-all duration-300 ease-in-out">
            <ul>
            <li><a href="#" class="block py-2 text-gray-700">Messages</a></li>
            <li><a href="#" class="block py-2 text-gray-700">Notifications</a></li>
            <li><a href="#" class="block py-2 text-gray-700">Settings</a></li>
            <li><a href="#" class="block py-2 text-gray-700">Communities</a></li>
            </ul>
        </div>
        </div>
    </GenLayout>
  </template>
  
  <script setup>
  import { ref, computed, onMounted, onUnmounted, watchEffect } from 'vue';
  import GenLayout from '@/Layouts/GenLayout.vue';
  import { LuMessageSquare, MdNotificationsNone, ClSettings, CaCloseOutline, HeOutlineCommunityMeeting, BxHomeAlt2, CaEventSchedule, HeOutlineMarketStall, IoOutlineBusiness } from '@kalimahapps/vue-icons';
  import TextField3 from '@/MyComponents/TextField3.vue';
  import { Link, usePage } from '@inertiajs/vue3';
  import Post from '@/MyComponents/Post.vue';
  import { useToast } from "vue-toastification";
  // import { Inertia } from '@inertiajs/inertia';
  

  const props = defineProps({
      posts: Array,
      isPostcodeVerified: Boolean,
      
  }) 

  const showNewPost = (newPost) => {
    props.posts.unshift(newPost);
    console.log('this is the new post ', newPost)
  }

  const { page } = usePage();
  // const flash = page.flash;

    // Track the posts, offset, and loading state
  const posts = ref([...props.posts]);
  const post_offset = ref(posts.value.length);
  const isLoading = ref(false);
  const toast = useToast();

    // Function to load more posts (when scrolled to the bottom)
  const loadMorePosts = async () => {
    if (isLoading.value) return; // Prevent multiple simultaneous API requests
    isLoading.value = true;

    axios.get(`/fetch_posts?offset=${post_offset.value}`).then((res) => {
        console.log(res.data.posts)
        posts.value.push(...res.data.posts);
        post_offset.value += res.data.posts.length; 
        isLoading.value = false;
    })
  };

  // Scroll event listener for lazy loading
  window.addEventListener('scroll', () => {
    if ((window.innerHeight + window.scrollY) >= document.body.offsetHeight) {
      loadMorePosts();
    }
  });

  // Manage the sidebar visibility
  const openSidebar = ref(false);
  
  // Store the current window width
  const windowWidth = ref(window.innerWidth);
  
  // Compute if the device is large (desktop/tablet)
  const isDesktop = computed(() => windowWidth.value >= 1024);
  
  // Toggle the sidebar on mobile
  const toggleSidebar = () => {
    openSidebar.value = !openSidebar.value;
  };
  
  // Handle resize event
  const handleResize = () => {
    windowWidth.value = window.innerWidth;  // Update window width
  };

  const handlenewPost = (newPost) => {
    if(newPost){
      posts.value.unshift(newPost)
    }
  }
  
  // Watch for window resize and update the layout accordingly
  watchEffect(() => {
    if (windowWidth.value < 1024) {
      openSidebar.value = false; // Hide sidebar on mobile when resized
    }
  });
  
  onMounted(() => {
    // console.log('Props received:', page);
    // Add resize event listener on mounted
    window.addEventListener('resize', handleResize);

    // listen to websocket events
    window.Echo.private('posts')
      .listen('NewPost', (e) => {
        posts.value.unshift(e.post)
        console.log('New message coming from websocket : ', e.post)
      })
  });
  
  onUnmounted(() => {
    // Clean up the resize event listener on unmount
    window.removeEventListener('resize', handleResize);
  });

  </script>
  
  <style scoped>
  /* Optional: Add transition for smoother sliding in the sidebar */
  </style>
  