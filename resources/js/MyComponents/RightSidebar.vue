<template>
    <aside v-if="isDesktop" class="lg:w-1/4 w-full bg-white px-3 pt-12 shadow-md">
        <ul class="">
            <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><BxHomeAlt2 class="md:text-2xl"/><span>Home</span></Link></li>
            <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><LuMessageSquare class="md:text-2xl" /><span>Messages</span></Link></li>
            <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><MdNotificationsNone class="md:text-2xl" /><span>Notifications</span></Link></li>
            <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><HeOutlineCommunityMeeting class="md:text-2xl" /><span>Communities</span></Link></li>
            <li class="py-3 px-4 hover:text-white hover:bg-primary hover:rounded-full transition-all ease-in-out duration-300"><Link href="/" class="flex items-center space-x-8"><ClSettings class="md:text-2xl" /><span>Settings</span></Link></li>
        </ul>
    </aside>
  </template>
  
  <script setup>
  import { Link } from '@inertiajs/vue3';
  import { LuMessageSquare, MdNotificationsNone, ClSettings, HeOutlineCommunityMeeting, BxHomeAlt2 } from '@kalimahapps/vue-icons';
  
  defineProps({
    isDesktop: Boolean,
}); 
  </script>
  
  <style scoped>
  /* Add any specific styles here */
  </style>
  