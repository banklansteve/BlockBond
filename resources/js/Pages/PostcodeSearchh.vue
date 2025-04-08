<script setup>
import { ref, watch, onMounted } from 'vue';

// Reactive variables
const selectedPostcode = ref('');
const suggestions = ref([]); // Store postcode suggestions
const details = ref(null); // Store details of the selected postcode
const nearestPostcodes = ref([]); // Store nearest postcodes

// Function to fetch postcode suggestions based on user input
const fetchPostcodeSuggestions = async (postcode) => {
  try {
    if (!postcode) return; // Don't fetch if postcode is empty
    // const response = await fetch(`/api/autocomplete-postcodes?query=${postcode}`);
    const response = await fetch(`/postcodes/autocomplete?query=${postcode}`);
    const data = await response.json();
    suggestions.value = data.suggestions; // Assume API returns suggestions in this format
  } catch (error) {
    console.error('Error fetching postcode suggestions:', error);
  }
};

// Function to fetch postcode details based on the selected postcode
const fetchPostcodeDetails = async (postcode) => {
  try {
    // const response = await fetch(`/api/get-postcode-details?postcode=${postcode}`);
    const response = await fetch(`/get-postcode-details/${postcode}`);
    const data = await response.json();
    
    details.value = data; // Store the details in the reactive variable
    fetchNearestPostcodes(postcode); // Fetch nearest postcodes once the main postcode is selected
  } catch (error) {
    console.error('Error fetching postcode details:', error);
  }
};

// Function to fetch nearest postcodes for the selected postcode
const fetchNearestPostcodes = async (postcode) => {
  try {
    // const response = await fetch(`/api/get-nearest-postcodes?postcode=${postcode}`);
    const response = await fetch(`/postcodes/${postcode}/nearest`);
    const data = await response.json();
    
    nearestPostcodes.value = data.nearestPostcodes; // Store the nearest postcodes
  } catch (error) {
    console.error('Error fetching nearest postcodes:', error);
  }
};

// Watch for changes in selectedPostcode
watch(selectedPostcode, (newPostcode) => {
  fetchPostcodeSuggestions(newPostcode);
  if (newPostcode) {
    fetchPostcodeDetails(newPostcode);
  }
});

// Optional: Triggering fetch when component is mounted
onMounted(() => {
  // You can initialize or fetch anything necessary on component mount
});
</script>

<template>
  <div>
    <!-- Input for typing postcode -->
    <input
      v-model="selectedPostcode"
      @input="fetchPostcodeSuggestions(selectedPostcode)"
      type="text"
      placeholder="Enter Postcode"
      class="border rounded p-2"
    />
    
    <!-- Suggestions list -->
    <ul v-if="suggestions.length > 0">
      <li
        v-for="suggestion in suggestions"
        :key="suggestion"
        @click="selectedPostcode = suggestion"
        class="cursor-pointer p-1 hover:bg-gray-200"
      >
        {{ suggestion }}
      </li>
    </ul>

    <!-- Display details for the selected postcode -->
    <div v-if="details">
      <h3 class="mt-4">Postcode Details</h3>
      <ul>
        <li><strong>European Electoral Region:</strong> {{ details.european_electoral_region }}</li>
        <li><strong>Region:</strong> {{ details.region }}</li>
        <li><strong>Parliamentary Constituency:</strong> {{ details.parliamentary_constituency }}</li>
        <li><strong>Admin District:</strong> {{ details.admin_district }}</li>
        <li><strong>NUTS:</strong> {{ details.nuts }}</li>
        <li><strong>PFA:</strong> {{ details.pfa }}</li>
      </ul>
    </div>

    <!-- Nearest postcodes list -->
    <div v-if="nearestPostcodes.length > 0">
      <h3 class="mt-4">Nearest Postcodes</h3>
      <ul>
        <li v-for="postcode in nearestPostcodes" :key="postcode">{{ postcode }}</li>
      </ul>
    </div>
  </div>
</template>
