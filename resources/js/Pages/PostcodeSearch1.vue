<template>
    <div class="min-h-screen flex items-center justify-center bg-gray-100">
      <div class="w-full max-w-md">
        <h1 class="text-3xl font-bold text-center mb-8">Postcode Lookup</h1>
        <form @submit.prevent="lookupPostcode" class="bg-white shadow-md rounded px-8 pt-6 pb-8 mb-4 relative">
          <div class="mb-4">
            <label class="block text-gray-700 text-sm font-bold mb-2" for="postcode">
              Postcode
            </label>
            <input
              class="shadow appearance-none border rounded w-full py-2 px-3 text-gray-700 leading-tight focus:outline-none focus:shadow-outline"
              id="postcode"
              type="text"
              v-model="postcode"
              @input="autocompletePostcode"
              placeholder="Enter postcode"
            />
            <div 
              v-if="suggestions.length" 
              class="absolute mt-1 w-full bg-white rounded-md shadow-lg border border-gray-200 overflow-hidden z-10"
            >
              <ul class="max-h-60 py-2 text-base overflow-auto focus:outline-none sm:text-sm">
                <li
                  v-for="suggestion in suggestions"
                  :key="suggestion"
                  @click="selectSuggestion(suggestion)"
                  class="cursor-pointer select-none relative py-2 px-4 hover:bg-gray-300 transition-colors duration-150"
                >
                  {{ suggestion }}
                </li>
              </ul>
            </div>
          </div>
          <div class="flex items-center justify-between">
            <button
              class="bg-blue-500 hover:bg-blue-700 text-white font-bold py-2 px-4 rounded focus:outline-none focus:shadow-outline"
              type="submit"
            >
              Lookup
            </button>
          </div>
        </form>
        <div v-if="postcodeData" class="bg-white shadow-md rounded px-8 py-5 pt-6 pb-8 mb-4">
          <h2 class="text-xl font-bold mb-4">Postcode Details</h2>
          <div v-for="(value, key) in displayData" :key="key" class="mb-2 py-2">
                <span class="font-bold">{{ formatKey(key) }}:</span> {{ value }}
          </div>
          <h3 class="text-lg font-bold mt-6 mb-2">Nearby Postcodes</h3>
          <ul class="list-disc pl-5">
                <li v-for="nearby in postcodeData.nearby" :key="nearby.postcode">
                {{ nearby.postcode }}
                </li>
          </ul>
        </div>
      </div>
    </div>
  </template>
  
  
  <script setup>
  import { ref, computed } from 'vue';
  import axios from 'axios';
  
  const postcode = ref('');
  const postcodeData = ref(null);
  const suggestions = ref([]);
  
  const displayData = computed(() => {
    if (!postcodeData.value) return {};
    const { postcode, name, region, european_electoral_region, admin_district, parliamentary_constituency, pfa } = postcodeData.value;
    return { postcode, name, region, european_electoral_region, admin_district, parliamentary_constituency, pfa };
});
  
  const lookupPostcode = async () => {
    try {
      const response = await axios.get(`/postcode/lookup?postcode=${postcode.value}`);
      postcodeData.value = response.data;
      suggestions.value = [];
    } catch (error) {
      console.error('Error looking up postcode:', error);
    }
  };
  
  const autocompletePostcode = async () => {
    if (postcode.value.length < 2) {
      suggestions.value = [];
      return;
    }
    try {
      const response = await axios.get(`/postcode/autocomplete?query=${postcode.value}`);
      suggestions.value = response.data;
    } catch (error) {
      console.error('Error autocompleting postcode:', error);
    }
  };
  
  const selectSuggestion = (suggestion) => {
    postcode.value = suggestion;
    suggestions.value = [];
    lookupPostcode();
  };
  
  const formatKey = (key) => {
    return key.split('_').map(word => word.charAt(0).toUpperCase() + word.slice(1)).join(' ');
  };
  </script>
  