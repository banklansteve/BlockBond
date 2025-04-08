<template>
     <aside v-if="isDesktop" class="lg:w-1/4 bg-white pt-12 px-3 shadow-md">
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
  </template>
  
  <script setup>
  import { Link } from '@inertiajs/vue3';
  import { LuMessageSquare, MdNotificationsNone, ClSettings, HeOutlineCommunityMeeting, CaEventSchedule, HeOutlineMarketStall, IoOutlineBusiness, BxHomeAlt2 } from '@kalimahapps/vue-icons';
  
  defineProps({
    isDesktop: Boolean,
}); 
  </script>
  
  <style scoped>
  /* Add any specific styles here */
  </style>
  