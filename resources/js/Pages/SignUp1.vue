<template>
    <div class="min-h-screen flex items-center justify-center bg-gray-100 p-6">
        <div class="bg-white p-4 rounded-lg shadow-md w-full max-w-lg px-6"> 
            <div class="mb-6 py-2">
                <h2 class="text-2xl font-semibold text-primary_var text-center">Register - Step {{ currentStep }} of 3</h2>
                <p class="text-gray-600 mt-5 text-lg">
                    {{ stepCaptions[currentStep - 1] }}
                </p>
            </div>
  
            <form @submit.prevent="submitForm">
                <div v-if="currentStep === 1" class="space-y-6">
                    <div class="space-y-2">
                        <input v-model="formData.first_name" type="text" placeholder="First Name" required
                            class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
                        <ErrorAlert :showError="v$.step1.first_name.$error" :errorMessage="v$.step1.first_name.$errors[0]?.$message" />
                    </div>
                    <div class="space-y-2">
                        <input v-model="formData.last_name" type="text" placeholder="Last Name" required
                        class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
                        <ErrorAlert :showError="v$.step1.last_name.$error" :errorMessage="v$.step1.last_name.$errors[0]?.$message" />
                    </div>
                </div>
        
                <div v-if="currentStep === 2" class="space-y-6">
                    <input v-model="formData.email" type="email" placeholder="Email" required
                        class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
                    <input v-model="formData.password" type="password" placeholder="Password" required
                        class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
                    <input v-model="formData.password_confirmation" type="password" placeholder="Confirm Password" required
                        class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
                </div>
        
                <div v-if="currentStep === 3" class="space-y-6">
                    <input v-model="formData.postcode" type="text" placeholder="Postcode" required
                        class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
                </div>
    
                <div class="mt-8 flex justify-between items-center">
                    <button v-if="currentStep > 1" @click="prevStep" type="button"
                            class="flex items-center text-blue-500 hover:text-blue-600 transition-colors duration-200">
                        <svg class="w-5 h-5 mr-2" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
                            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M15 19l-7-7 7-7"></path>
                        </svg>
                        Previous
                    </button>
                    <button v-if="currentStep < 3" @click="nextStep" type="button"
                            class="flex items-center text-blue-500 hover:text-blue-600 transition-colors duration-200">
                        Next
                        <svg class="w-5 h-5 ml-2" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
                            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 5l7 7-7 7"></path>
                        </svg>
                    </button>
                </div>
        
                <button v-if="currentStep === 3" type="submit"
                        class="mt-8 w-full bg-blue-500 text-white py-2 px-4 rounded-full hover:bg-blue-600 transition-colors duration-200">
                    Register
                </button>
            </form>
        </div>
    </div>
  </template>
  
  <script setup>
  import { ref, reactive, computed, watch } from 'vue';
  import useVuelidate from '@vuelidate/core';
  import { required, helpers, minLength, maxLength, email, sameAs } from '@vuelidate/validators'
  import ErrorAlert from '@/MyComponents/FormErrorAlert.vue';
  
  const currentStep = ref(1);

  const formData = reactive({
    first_name: '',
    last_name: '',
    email: '',
    password: '',
    password_confirmation: '',
    postcode: ''
  });
  
  const stepCaptions = [
    'Enter your first and last names',
    'Enter your email and password',
    'Your Postcode'
  ];
  
  const nextStep = async() => {
    const currentStepRules = v$.value[`step${currentStep.value}`]
    await currentStepRules.$touch()
    const isStepValid = !currentStepRules.$invalid


    if (isStepValid) {
        if (currentStep.value < 3) {
            currentStep.value++;
        }
    }else{
        console.log('errors on form')
        // currentStepRules.$touch();
    }
  };

  watch(formData, () => {
    v$.value.$reset()
  }, 
  { deep: true }
  )
  
  const prevStep = () => {
    if (currentStep.value > 1) {
      currentStep.value--;
    }
  };
  
  const step1Rules = computed(() => ({
    first_name: { 
        required: helpers.withMessage('First name field required.', required), 
        minLength: helpers.withMessage('Name must be a minimum of 5 characters.', minLength(5)), 
    },
    last_name: { 
        required: helpers.withMessage('Last name field required', required), 
    },
  }))

  const step2Rules = computed(() => ({
        email: {
            required: helpers.withMessage('Email field required.', required), 
            email: helpers.withMessage('Please enter a valid email address', email),
        },
        password: {
            required: helpers.withMessage('Password field required.', required), 
            minLength: helpers.withMessage('Password field must be at least 5 characters.', minLength(5)), 
            maxLength: helpers.withMessage('Password field must not excess 12 characters.', maxLength(12)), 
        },
        password_confirmation: {
            required: helpers.withMessage('The confirm password field is required', required),
            sameAsPassword: helpers.withMessage('Passwords do not match.', sameAs(formData.password)),
        },
  }))

  const step3Rules = computed(() => ({
    postcode: {
        required: helpers.withMessage('The postcode field is required', required),
    }
  }))

    const v$ = useVuelidate({
        step1:step1Rules, step2:step2Rules, step3:step3Rules
    }, formData);

    const submitForm = () => {
        v$.value.$touch();
        if (v$.value.$invalid) {
            console.log('Form failed validation')
            return
        }
        console.log('Submitting form data:', formData);
        // Implement your registration logic here
    };
  </script>
  