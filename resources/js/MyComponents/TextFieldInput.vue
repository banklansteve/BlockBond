<template>
    <div class="flex items-center space-x-2 p-4">
      <!-- Avatar -->
      <!-- <img
        v-if="userAvatar"
        :src="userAvatar"
        alt="User Avatar"
        class="w-8 h-8 rounded-full border-2 border-gray-300"
      /> -->
      <!-- Avatar -->
        <template v-if="user.profile_photo_path">
            <img :src="user.avatar" alt="Avatar" class="w-8 h-8 rounded-full object-cover" />
        </template>
        <template v-else>
            <div class="flex items-center justify-center w-8 h-8 rounded-full text-white font-bold">
                <div class="relative inline-flex items-center justify-center w-8 h-8 overflow-hidden bg-primary rounded-full dark:bg-gray-600">
                    <span class="font-medium text-md text-white dark:text-gray-300 tracking-wide">{{ user && user.initials }}</span>
                </div>
            </div>
        </template>
  
      <!-- Dynamic Textfield / Textarea -->
      <div class="w-full">
        <input
          v-if="!isEditing"
          :value="modelValue"
          :placeholder="placeholder"
          @focus="isEditing = true"
          @input="updateInput($event.target.value)"
          class="w-full border-0 border-b-2 border-gray-300 focus:ring-2 focus:ring-primary focus:outline-none transition-all duration-200"
        />
        <textarea v-else :value="modelValue" :placeholder="placeholder" rows="2" 
            @blur="stopEditing"
            @keydown.enter.prevent="submitComment"
            @input="updateInput($event.target.value)"
            class="w-full resize-none border rounded-lg border-gray-300 focus:ring-2 focus:ring-primary focus:outline-none bg-white transition-all duration-200" />

        <!-- Submit Button -->
        <button v-if="showSubmit" @click="submitComment" :disabled="isSubmitting"
            class="mt-2 px-4 py-2 bg-primary text-white rounded-lg hover:bg-primary_var focus:outline-none transition-all duration-200">
            <span v-if="!isSubmitting">Post Comment</span> <span v-if="isSubmitting"><McLoading4Line class="animate-spin"/></span>
        </button>
      </div>
    </div>
  </template>
  
  <script setup>
  import { ref, defineProps, defineEmits, computed } from "vue";
  import {McLoading4Line} from '@kalimahapps/vue-icons';
  
  // Props to make the component reusable
  const props = defineProps({
    modelValue: {
      type: String,
      default: "",
    },
    placeholder: {
      type: String,
      default: "Type something...",
    },
    userAvatar: {
      type: String,
      required: true,
    },
    user: {
        type: Object,
        required: true,
    },
    post: {
        type: Number,
        required: true,
    }
});
  
  const emit = defineEmits(["update:modelValue", "submitComment"]);
  
  // Local reactive state to handle the editing mode
  const isEditing = ref(false);

  const inputValue = ref(props.modelValue);

  const isSubmitting = ref(false)
  
  // Update function for two-way binding
  const updateValue = (value) => {
    emit("update:modelValue", value);
  };

  const showSubmit = computed(() => inputValue.value.trim().length > 0);


// Start editing
const startEditing = () => {
  isEditing.value = true;
};

// Stop editing
const stopEditing = () => {
  if (!inputValue.value.trim()) {
    isEditing.value = false;
  }
};

// Update input value
const updateInput = (value) => {
  inputValue.value = value;
  emit("update:modelValue", value);
};

// Submit comment
const submitComment = () => {
    if (!inputValue.value.trim()) return;
   
    isSubmitting.value = true;
    axios.post(`/post-comment/${props.post}`, {
        body: inputValue.value,
    }).then((res) => {
        isSubmitting.value = false;
        inputValue.value = "";
        emit("submitComment", res.data); 
        // console.log(res.data)
    }).catch((err) => {
        isSubmitting.value = false;
        console.log(err)
    })
    // emit("submitComment", inputValue.value); // Emit the comment to the parent
    // inputValue.value = ""; // Clear input
    isEditing.value = false; // Exit editing mode
};
  </script>
  