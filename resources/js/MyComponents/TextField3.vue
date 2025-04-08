<template>
    <div class="w-full mx-auto bg-white p-4 rounded-lg" >
        <div class="w-full mx-auto flex space-x-4">
            <div class="rounded-full overflow-hidden w-8 h-8">
                <div class="relative inline-flex items-center justify-center w-8 h-8 overflow-hidden bg-primary rounded-full dark:bg-gray-600">
                    <span class="font-medium text-sm text-white dark:text-gray-300">SM</span>
                </div>
            </div>
            <div class="w-full">
              <div @click="activateInput" class="w-full cursor-pointer">
                <input 
                  v-show="!isActive"
                  type="text"
                  :placeholder="placeholder"
                  class="w-full text-gray-700 placeholder-gray-500 focus:outline-none border-none"
                  readonly
                />
              </div>
        
              <!-- Textarea with Transition -->
              <transition name="fade">
                <div v-if="isActive" class="border border-gray-200 rounded-lg ">
                  <textarea v-model="form.body" rows="2" 
                    class="w-full resize-none bg-white rounded-lg p-4 text-gray-700 focus:outline-none border-none"></textarea>
                </div>
              </transition>
            </div>
        </div>
  
      <!-- Action Icons -->
      <transition name="fade">
        <div v-if="isActive" class="flex items-center mt-3 space-x-12 text-gray-500 justify-center">
          <button @click="addEmoji" class="hover:text-gray-700">
                <BsEmojiGrin class="text-gray-500 text-md" />
          </button>
          <button @click="addGif" class="hover:text-gray-700">
                <BsFiletypeGif class="text-gray-500 text-md" />
          </button>
          <label for="file-upload" class="cursor-pointer hover:text-gray-700">
                <BxImages class="text-gray-500 text-md" />
          </label>
          <input id="file-upload" type="file" class="hidden" @change="handleFileUpload"/>
        </div>
      </transition>
  
      <!-- Submit Button -->
      <transition name="fade">
        <div
          v-if="showSubmit"
          class="text-center mt-4"
        >
          <button
            @click.prevent="submitPost"
            class="bg-primary text-white shadow hover:bg-primary_var rounded-lg px-6 w-full md:w-1/2 md:px-8 py-2 transition-all duration-300 hover:opacity-90 focus:outline-none"
          >
            Post
          </button>
        </div>
      </transition>
    </div>
  </template>
  
  <script setup>
  import { ref, computed, defineProps, defineEmits } from "vue";
  import { useForm } from '@inertiajs/vue3';
  import { BsEmojiGrin, BsFiletypeGif, BxImages} from '@kalimahapps/vue-icons';

  const props = defineProps({
    placeholder: {
        type: String
    },
    // isPostcodeVerified: Boolean
  })

//  handle form submit
  const form = useForm({
      body: "", // Content of the post
      files: null, // File uploads
  });
  
  // States
  const isActive = ref(false); // To control the activation of the textarea
//   const postContent = ref(""); // To store post content
  const selectedFiles = ref([]); // To store uploaded files

  // Show submit button only if content exists
  const showSubmit = computed(() => form.body.trim() || form.files !== null); 

  const emit = defineEmits(['post-created', 'postcode-not-verified'])
  
  
  // Activate the textarea
  const activateInput = () => {
    // if(props.isPostcodeVerified){
      isActive.value = true;
    // }else{
      // console.log('not verified')
      // emit('postcode-not-verified')
      // isActive.value = false;
    // }
  };
  
  // Add emoji (placeholder logic for now)
  const addEmoji = () => {
    form.body += "😊";
  };
  
  // Add GIF (placeholder logic for now)
  const addGif = () => {
    form.body += "GIF";
  };
  
  // Handle file upload
  const handleFileUpload = (event) => {
    const files = event.target.files;
    if (files.length) {
        form.files = files[0];
    //   selectedFiles.value = Array.from(files); // Store selected files
    }
  };

 
  // Submit the post
  const submitPost = () => {
    form.post('/new-post', {
        onSuccess: (resp) => {
            emit('post-created', resp.props.newPost)
            // console.log('new post has been created-coming from TextField component ', resp.props.newPost)
            isActive.value = false
            form.reset()
        },
        onError: (errors) => {
            console.error(errors); // Handle validation errors
        },
    })
    // emit('post-created', form.postContent)
    // console.log("Post Content:", form.postContent);
    // console.log("Selected Files:", form.files);
    // Reset states after submission
    form.body = "";
    form.files = [];
    isActive.value = false;
  };
  </script>
  
  <style scoped>
  .fade-enter-active,
  .fade-leave-active {
    transition: opacity 0.3s;
  }
  .fade-enter-from,
  .fade-leave-to {
    opacity: 0;
  }
  </style>
  