<template>
    <GuestLayout>
     <div class="flex items-center justify-center w-full">
        <div class="bg-white p-2 rounded-lg w-full max-w-lg"> 
            <h2 class="text-2xl font-semibold text-primary_var text-center">Register - Step {{ currentStep }} of 3</h2>
            <p class="text-gray-600 mt-5 text-lg px-2">{{ stepCaptions[currentStep - 1] }}</p>
            <div class="w-full mx-auto md:px-2 mt-8">
                <component :is="currentStepComponent" :form="formData" ref="currentStepRef" @updateForm="updateForm" />
                <!-- <component :is="currentStepComponent" v-bind="formRefs" ref="currentStepRef" /> -->

                <div class="w-full mt-8 px-2 space-x-4 flex justify-between items-center">
                    <div class="w-full flex justify-between items-center">
                        <button v-if="currentStep > 1" @click="prevStep" type="button" class="px-4 py-2 bg-transparent text-primary rounded-full hover:bg-primary hover:text-white transition-all ease-in-out duration-300 flex items-center justify-between"><AkArrowLeft class="text-xl" /><span class="ml-2">Previous</span></button>
                        <button v-if="currentStep < 3" @click="nextStep" type="button" class="px-4 py-2 bg-transparent text-primary rounded-full hover:bg-primary hover:text-white transition-all ease-in-out duration-300 flex items-center justify-between"> <span class="mr-2">Next</span><AkArrowRight class="text-xl" /></button>
                        <button v-if="currentStep === 3" @click="submitForm" type="submit" class="px-5 py-2 bg-primary text-white rounded-md hover:bg-primary_var hover:shadow-lg transition-all ease-in-out duration-300">Register</button>
                    </div>
                </div>
                <div class="p-4 mx-auto text-center" v-if="currentStep == 1">
                    <div class="text-base text-gray-600">Already registered? <Link :href="route('signin')">Login</Link></div>
                </div>
           </div>
        </div>
    </div>
    </GuestLayout>
</template>

<script setup>
import { ref, shallowRef, computed, toRefs } from 'vue';
import { useForm, Link } from '@inertiajs/vue3';
// import useVuelidate from '@vuelidate/core';
import RegisterOne from '@/PageComponents/RegisterOne.vue';
import RegisterTwo from '@/PageComponents/RegisterTwo.vue';
import RegisterThree from '@/PageComponents/RegisterThree.vue';
import { AkArrowLeft, AkArrowRight } from '@kalimahapps/vue-icons';
import GuestLayout from '@/Layouts/MyGuestLayout.vue';

const components = [RegisterOne, RegisterTwo, RegisterThree];

const currentStep = ref(1)

const currentStepComponent = computed(() => components[currentStep.value - 1]);
const currentStepRef = ref(null);

const currentIndex = ref(0);

const currentComponent = shallowRef(components[currentIndex.value]);

const formData = useForm({
    first_name: '',
    last_name: '',
    email: '',
    password: '',
    password_confirmation: '',
    postcode: '',
    acceptTerms: false
  });

  const formRefs = toRefs(formData)

  const stepCaptions = [
    'Enter your first and last names',
    'Enter your email and password',
    'Your Postcode'
  ];

  const nextStep = async () => {
    if (await currentStepRef.value.validate()) {
        if (currentStep.value < 3) {
        currentStep.value++;
        }
    }
};

const prevStep = () => {
  if (currentStep.value > 1) {
    currentStep.value--;
  }
};

const updateForm = (newData) => {
  console.log(newData)
}

  const submitForm = async() => {
    const isValid = await currentStepRef.value.validate();
    
    if(isValid){
        // isSubmitting.value = true
        // isDisabled.value = true
        formData.post('/register', {
            preserveScroll: true,
            preserveState: true,
            onSuccess: () => {
                formData.reset()
            }
        })
    } 
  };

    // const goToNext = async() => {
    //     const isValid = await validateCurrentComponent();
    //     if (isValid && currentIndex.value < components.length - 1) {
    //         currentIndex.value++;
    //         currentComponent.value = components[currentIndex.value];
    //     }
    // };

    // const validateCurrentComponent = () => {
    // // This will be called from each child component to trigger validation
    //     return new Promise((resolve) => {
    //         const validationResult = v$.value.$validate();
    //         resolve(validationResult);
    //     });
    // };

  const handleSubmit = () => {

  }

</script>