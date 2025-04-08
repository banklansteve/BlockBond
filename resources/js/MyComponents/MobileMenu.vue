<template>
    <div class="pt-2">
      <button @click="toggleMenu" class="lg:hidden fixed top-4 left-4 z-50">
        <span class="text-xl">☰</span>
      </button>
  
      <div
        v-if="isMenuOpen"
        class="fixed inset-0 bg-white z-40 flex flex-col p-6 space-y-4 shadow-lg overflow-y-auto"
      >
        <button @click="toggleMenu" class="self-end text-2xl font-bold">&times;</button>
        <ul>
          <li v-for="link in links" :key="link.name" class="mb-2">
            <a
              :href="link.url"
              class="block text-gray-700 hover:bg-primary hover:text-white p-2 rounded-lg transition"
            >
              {{ link.name }}
            </a>
          </li>
        </ul>
      </div>
    </div>
  </template>
  
  <script setup>
  import { ref } from "vue";
  
  const isMenuOpen = ref(false);
  const links = [
    { name: "Home", url: "#" },
    { name: "Profile", url: "#" },
    { name: "Messages", url: "#" },
    { name: "Settings", url: "#" },
  ];
  
  const toggleMenu = () => {
    isMenuOpen.value = !isMenuOpen.value;
  };
  </script>
  
  <style scoped>
  /* Add hover transition for mobile menu */
  </style>
  