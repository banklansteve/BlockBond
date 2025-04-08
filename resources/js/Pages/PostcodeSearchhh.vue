<template>
    <div class="min-h-screen flex items-center justify-center bg-gray-50 px-4">
      <div class="w-full max-w-md bg-white p-6 rounded-lg shadow-lg">
        <h2 class="text-2xl font-bold text-gray-800 text-center mb-4">Find Your Postcode</h2>
        <p class="text-sm text-gray-600 text-center mb-6">Type your postcode to see suggestions and nearby locations.</p>
  
        <!-- Input Field -->
        <div class="relative">
          <label for="postcode" class="block text-sm font-medium text-gray-700">Postcode</label>
          <input
            id="postcode"
            type="text"
            v-model="postcode"
            @input="fetchPostcodeSuggestions(selectedPostcode)"
            class="mt-1 block w-full px-4 py-2 border border-gray-300 rounded-md shadow-sm focus:ring-primary_var focus:border-primary_var sm:text-sm"
            placeholder="Enter postcode (e.g., MR1 2BC)"
          />
          <!-- Autocomplete Suggestions -->
          <ul
            v-if="suggestions.length > 0"
            class="absolute z-10 mt-1 w-full bg-white border border-gray-300 rounded-md shadow-lg max-h-40 overflow-auto"
          >
            <li
              v-for="(suggestion, index) in suggestions"
              :key="index"
              @click="selectPostcode"
              class="px-4 py-2 hover:bg-primary_var hover:text-white cursor-pointer text-sm"
            >
              {{ suggestion }}
            </li>
          </ul>
        </div>

        <div class="text-2xl text-gray-700" v-if='selectedPostcode'>Selected Postcode is {{selectedPostcode.admin_district }}</div>
        
        <!-- Display details for the selected postcode -->
      <div v-if="postcodeDetails">
        <h3 class="mt-4">Postcode Details</h3>
        <ul>
          <li><strong>European Electoral Region:</strong> {{ postcodeDetails.european_electoral_region }}</li>
          <li><strong>Region:</strong> {{ postcodeDetails.region }}</li>
          <li><strong>Parliamentary Constituency:</strong> {{ postcodeDetails.parliamentary_constituency }}</li>
          <li><strong>Admin District:</strong> {{ postcodeDetails.admin_district }}</li>
          <li><strong>NUTS:</strong> {{ postcodeDetails.nuts }}</li>
          <li><strong>PFA:</strong> {{ postcodeDetails.pfa }}</li>
        </ul>
      </div>
        <!-- Nearest postcodes list -->
    <div v-if="nearbyPostcodes.length > 0">
      <h3 class="mt-4">Nearest Postcodes</h3>
      <ul>
        <li v-for="postcode in nearbyPostcodes" :key="postcode">{{ postcode }}</li>
      </ul>
    </div>
      </div>
    </div>
  </template>

<script setup>
import { ref, watchEffect, watch} from "vue";
import axios from "axios";

const postcode = ref("");
const selectedPostcode = ref(null);
const suggestions = ref([]);
const nearbyPostcodes = ref([]);
const postcodeDetails = ref(null)

// Fetch postcode suggestions as the user types
const fetchPostcodeSuggestions = async () => {
  if (postcode.value.length < 2) {
    suggestions.value = [];
    return;
  }
  try {
    const response = await axios.get(`/postcodes/autocomplete?query=${postcode.value}`);
    suggestions.value = response.data.result.map((item) => item.postcode);
  } catch (error) {
    console.error("Error fetching postcode suggestions:", error);
  }
};

// Select a postcode and fetch nearby postcodes
const fetchNearestPostcodes = async (postcode) => {
  selectedPostcode.value = postcode;
  suggestions.value = [];
  try {
    const response = await axios.get(`/postcodes/${postcode}/nearest`);
      console.log(selectedPostcode)
    nearbyPostcodes.value = response.data.result.map((item) => item.postcode);
  } catch (error) {
    console.error("Error fetching nearby postcodes:", error);
  }
};

// Watch for changes in selectedPostcode
watch(selectedPostcode, (newPostcode) => {
    fetchPostcodeSuggestions(newPostcode);
    if (newPostcode) {
        fetchPostcodeDetails(newPostcode);
    }
});

// Function to fetch postcode details based on the selected postcode
const fetchPostcodeDetails = async (postcode) => {
try {
  // const response = await fetch(`/api/get-postcode-details?postcode=${postcode}`);
  const response = await fetch(`/get-postcode-details/${postcode}`);
  const data = await response.json();
  
  postcodeDetails.value = data; // Store the details in the reactive variable
  fetchNearestPostcodes(postcode); // Fetch nearest postcodes once the main postcode is selected
} catch (error) {
  console.error('Error fetching postcode details:', error);
}
};

// Function to select a postcode from the suggestions
const selectPostcode = (postcode) => {
  selectedPostcode.value = postcode;
  suggestions.value = []; // Clear suggestions to close the dropdown
};

</script>

<style>
/* Tailwind CSS handles most of the styling. Add additional styles if needed. */
</style>
