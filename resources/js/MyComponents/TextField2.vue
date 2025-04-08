<template>
    <div class="w-full max-w-lg mx-auto bg-white p-4 rounded-lg">
      <!-- Label and Text Input -->
      <div class="flex space-x-4">
        <div>
            <div class="rounded-full overflow-hidden w-8 h-8">
                <div class="relative inline-flex items-center justify-center w-8 h-8 overflow-hidden bg-primary rounded-full dark:bg-gray-600">
                    <span class="font-medium text-sm text-white dark:text-gray-300">SM</span>
                </div>
            </div>
        </div>
        <div
          class="flex flex-1 items-center space-x-3 bg-white border border-gray-200 rounded-lg p-2 hover:shadow-sm transition"
          @click="activateTextArea">
          <input v-if="!isActive" id="post-input" type="text"
            placeholder="What's on your mind?"
            class="flex-1 bg-transparent outline-none border-none" readonly/>
          
         <textarea v-if="isActive" :v-model="postContent" rows="3"
            class="flex-1 bg-transparent outline-none resize-none border-none"
            ></textarea>
        </div>
      </div>
  
      <!-- Media Buttons and Submit -->
      <div v-if="isActive" class="mt-3">
        <div class="flex space-x-8">
            <div class="flex justify-around space-x-12 ml-12">
                <button class="flex flex-col items-center text-gray-600 hover:text-primary focus:outline-none">
                    <LiPicture class="text-gray-400 text-md"/>
                </button>
                <button class="flex flex-col items-center text-gray-500 hover:text-primary focus:outline-none">
                    <BsFiletypeGif class="text-gray-400 text-md"/>
                </button>
            </div>
        </div>
  
        <!-- <div class="mt-3 text-center">
          <button 
            @click="submitPost"
            class="text-center bg-primary text-white py-2 px-8 rounded-lg shadow hover:bg-primary_var transition">
            Submit Post
          </button>
        </div> -->
      </div>
    </div>
  </template>
  
  <script setup>
  import { ref } from 'vue';
  
  const isActive = ref(false); // Tracks if text area is active
  const postContent = ref(''); // Stores post content
  const label = ref("What's on your mind?"); // Label for textfield
  import { LiPicture, BsFiletypeGif } from '@kalimahapps/vue-icons'; 
  
  // Activate the textarea on click
  const activateTextArea = () => {
    isActive.value = true;
  };
  
  // Simulate media upload actions
  const uploadImage = () => alert('Upload image clicked!');
  const uploadVideo = () => alert('Upload video clicked!');
  const uploadDocument = () => alert('Upload document clicked!');
  const uploadGIF = () => alert('Upload GIF clicked!');
  
  // Media options
  const mediaOptions = [
    { label: 'Photo', icon: 'image', action: uploadImage },
    { label: 'Video', icon: 'videocam', action: uploadVideo },
    { label: 'Document', icon: 'description', action: uploadDocument },
    { label: 'GIF', icon: 'gif', action: uploadGIF },
  ];
  
  // Simulate post submission
  const submitPost = () => {
    if (!postContent.value.trim()) {
      alert(postContent.value);
      return;
    }
    alert(`Post submitted: ${postContent.value}`);
    // Reset state
    isActive.value = false;
    postContent.value = '';
  };
  </script>
  
  <style scoped>
  .material-icons {
    font-size: 24px;
  }
  </style>
  