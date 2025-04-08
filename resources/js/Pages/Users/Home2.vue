<template>
    <GenLayout>
    <div class="flex flex-col lg:flex-row min-h-screen bg-gray-100">
      <!-- Mobile: Burger menu icon -->
      <div class="lg:hidden fixed top-4 left-4 z-10">
        <button @click="toggleSidebar" class="p-2 bg-gray-800 text-white rounded-md">
          <svg xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24" stroke="currentColor" class="w-6 h-6">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M4 6h16M4 12h16M4 18h16"></path>
          </svg>
        </button>
      </div>
  
      <!-- Sidebar (for large devices) -->
      <aside :class="{'lg:w-1/4 w-full lg:h-screen bg-white p-4 shadow-md lg:fixed lg:left-0 lg:top-0 lg:bottom-0': true, 
                      'h-[30vh] transition-all duration-300': isMobileSidebarOpen,
                      'hidden': !isMobileSidebarOpen && !isDesktop}">
        <ul>
          <li><a href="#" class="block py-2 text-gray-700">Friends</a></li>
          <li><a href="#" class="block py-2 text-gray-700">Communities</a></li>
          <li><a href="#" class="block py-2 text-gray-700">Settings</a></li>
        </ul>
      </aside>
  
      <!-- Main Content (Posts) -->
      <main class="flex-1 lg:ml-1/4 p-4">
        <div class="bg-white p-6 rounded-lg shadow-lg">
          <h1 class="text-2xl font-semibold text-gray-800">Timeline Posts</h1>
          <p class="mt-4 text-gray-600">This is where the posts will be displayed...</p>
        </div>
      </main>
    </div>
    </GenLayout>
  </template>
  
  <script setup>
  import { ref, computed } from 'vue';
  import GenLayout from '@/Layouts/GenLayout.vue';
  
  const isMobileSidebarOpen = ref(false);
  const toggleSidebar = () => {
    isMobileSidebarOpen.value = !isMobileSidebarOpen.value;
  };
  
  // Check if the screen size is large (desktop/tablet)
  const isDesktop = computed(() => window.innerWidth >= 1024);
  </script>
  
  <style scoped>
  /* You can adjust the transition for a smoother opening of the sidebar */
  aside {
    transition: all 0.3s ease-in-out;
  }
  </style>
  