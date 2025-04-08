<template>
    <div class="relative mx-auto">
      <!-- Label (optional) -->
      <label
        v-if="label"
        :for="id"
        class="block mb-1 text-sm font-medium text-slate-700"
      >
        {{ label }}
      </label>
  
      <div
        :class="[
          'flex items-start border border-gray-50 rounded-md overflow-hidden',
          rows ? 'focus-within:ring-2' : 'focus-within:ring-1',
          'focus-within:ring-primary',
          'bg-white'
        ]"
      >
        <!-- Slot for left icon (optional) -->
        <slot name="left-icon"></slot>
  
        <!-- Input or Textarea -->
        <component
          :is="rows ? 'textarea' : 'input'"
          :id="id"
          :type="!rows ? type : undefined"
          :placeholder="placeholder"
          :value="modelValue"
          @input="$emit('update:modelValue', $event.target.value)"
          :rows="rows"
          class="w-full px-3 py-2 text-gray-700 focus:outline-none focus:ring-0 resize-none bg-white overflow-y-auto rounded-md"/>
  
        <!-- Slot for right icon (optional) -->
        <slot name="right-icon"></slot>
      </div>
  
      <!-- Error Message (optional) -->
      <p v-if="error" class="mt-1 text-sm text-red-500">{{ error }}</p>
    </div>
  </template>
  
  <script>
  import { defineComponent } from 'vue';
  
  export default defineComponent({
    props: {
      modelValue: {
        type: String,
        default: ''
      },
      label: {
        type: String,
        default: ''
      },
      type: {
        type: String,
        default: 'text'
      },
      placeholder: {
        type: String,
        default: ''
      },
      id: {
        type: String,
        default: ''
      },
      error: {
        type: String,
        default: ''
      },
      rows: {
        type: Number,
        default: null // Null means it's an input, not a textarea
      }
    },
    emits: ['update:modelValue'],
    setup() {
      return {};
    }
  });
  </script>
  
  <style scoped>
  /* You can add custom styles here if needed */
  </style>
  