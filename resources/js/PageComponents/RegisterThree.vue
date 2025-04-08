<template>
    <div class="w-full space-y-6">
        <div class="space-y-4 relative">
            <input v-model="form.postcode" type="text" placeholder="Start Typing Postcode..." required @input="fetchPostcodeSuggestions"
                        class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
            <ErrorAlert :showError="v$.postcode.$error" :errorMessage="v$.postcode.$errors[0]?.$message" /> 
            <div class="mt-6 space-x-2 space-y-3">
                <input id="terms-checkbox" type="checkbox" v-model="form.acceptTerms" @blur="v$.acceptTerms.$touch()" class="w-4 h-4 text-primary bg-gray-100 border-gray-300 rounded focus:ring-blue-500 focus:ring-2">
                <label for="terms-checkbox" class="ml-2 text-md font-medium text-gray-700">
                    I agree to the <a href="#" class="text-blue-700 hover:underline">Terms and Conditions</a>
                </label>
                <ErrorAlert :showError="v$.acceptTerms.$error" :errorMessage="v$.acceptTerms.$errors[0]?.$message" /> 
            </div>
            <div>
                <ul v-if="suggestions.length > 0"
                    class="absolute z-10 mt-1 w-full bg-white border border-gray-300 rounded-md shadow-lg max-h-40 overflow-auto">
                    <li v-for="(suggestion, index) in suggestions" :key="index" @click="selectSuggestion(suggestion)"
                    class="px-4 py-2 hover:bg-primary_var hover:text-white cursor-pointer text-sm">
                    {{ suggestion }}
                    </li>
                </ul>
            </div>
        </div>
    </div>
</template>

<script setup>
import { ref, watch } from 'vue';
import { useVuelidate } from '@vuelidate/core';
import { helpers, required } from '@vuelidate/validators';
import ErrorAlert from '@/MyComponents/FormErrorAlert.vue';

const props = defineProps({
    form: Object
})

// states
const localForm = ref({ ...props.form }); 
const selectedPostcode = ref(null);
const suggestions = ref([]);

watch(
    () => props.form,
    (newVal) => {
        localForm.value = {...newVal};
    },
    { deep: true }
);

const rules = {
    postcode: {
        required: helpers.withMessage('The postcode field is required', required),
    },
    acceptTerms: {
        required: helpers.withMessage('You must accept the terms and conditions', (value) => value === true)
    }
};

const v$ = useVuelidate(rules, props.form);

const emit = defineEmits(['update:modelValue']);

const validate = async () => {
  const result = await v$.value.$validate();
  emit('update:modelValue', localForm);
  return result;
};

const fetchPostcodeSuggestions = async() =>{
    // console.log(props.form.postcode.length)
    if (props.form.postcode.length < 3) {
      suggestions.value = [];
      return;
    }
    try {
      const response = await axios.get(`/postcode/autocomplete?query=${props.form.postcode}`);
      suggestions.value = response.data;
     
    } catch (error) {
    //   console.error("Error fetching postcode suggestions:", error);
    }
}

const selectSuggestion = (suggestion) => {
    selectedPostcode.value = suggestion;
    props.form.postcode = suggestion
    suggestions.value = [];
    // lookUpPostCode()
    // console.log(selectedPostcode.value)
}

const lookUpPostCode = () => {
    //no need as i will get the details after saving the user details
}

defineExpose({ validate });
</script>