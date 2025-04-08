<template>
    <div class="w-full space-y-6">
        <div class="space-y-2">
            <input v-model="form.email" type="email" placeholder="Email" required @blur="v$.email.$touch()"
                class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
            <ErrorAlert :showError="v$.email.$error" :errorMessage="v$.email.$errors[0]?.$message" /> 
        </div>
        <div class="space-y-2">   
            <input v-model="form.password" type="password" placeholder="Password" required @blur="v$.password.$touch()"
                class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
            <ErrorAlert :showError="v$.password.$error" :errorMessage="v$.password.$errors[0]?.$message" />  
        </div>
        <div class="space-y-2">  
            <input v-model="form.password_confirmation" type="password" placeholder="Confirm Password" required  @blur="v$.password_confirmation.$touch()"
                class="w-full px-4 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
            <ErrorAlert :showError="v$.password_confirmation.$error" :errorMessage="v$.password_confirmation.$errors[0]?.$message" />
        </div>
    </div>
</template>

<script setup>
import { ref, watch, computed } from 'vue';
import { useVuelidate } from '@vuelidate/core';
import { helpers, required, email, minLength, maxLength, sameAs } from '@vuelidate/validators';
import ErrorAlert from '@/MyComponents/FormErrorAlert.vue';

const props = defineProps({
    form: Object
})

const localForm = ref({ ...props.form }); 

watch(
    () => props.form,
    (newVal) => {
        localForm.value = {...newVal};
    },
    { deep: true }
);

const rules = computed(() => ({
    email: {
        required: helpers.withMessage('Email field is required.', required), 
        email: helpers.withMessage('Please enter a valid email address', email),
    },
    password: {
        required: helpers.withMessage('Password field is required.', required), 
        minLength: helpers.withMessage('Password field must be at least 5 characters.', minLength(5)), 
        maxLength: helpers.withMessage('Password field must not excess 12 characters.', maxLength(12)), 
    },
    password_confirmation: {
        sameAs: helpers.withMessage('Passwords do not match', sameAs(props.form.password))
    },
}));

const v$ = useVuelidate(rules, props.form);

const emit = defineEmits(['update:modelValue']);

const validate = async () => {
  const result = await v$.value.$validate();
  emit('update:modelValue', localForm);
  return result;
};

defineExpose({ validate });
</script>