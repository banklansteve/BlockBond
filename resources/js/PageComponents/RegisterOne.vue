<template>
    <div class="w-full space-y-6">
        <div class="space-y-2">
            <input v-model="form.first_name" type="text" placeholder="First Name" required @blur="v$.first_name.$touch()"
                class="w-full px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
            <ErrorAlert :showError="v$.first_name.$error" :errorMessage="v$.first_name.$errors[0]?.$message" />
        </div>
        <div class="space-y-2">
            <input v-model="form.last_name" type="text" placeholder="Last Name" required @blur="v$.last_name.$touch()"
            class="w-full px-4 py-3 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-blue-500">
            <ErrorAlert :showError="v$.last_name.$error" :errorMessage="v$.last_name.$errors[0]?.$message" />
        </div>
  </div>
</template>

<script setup>
import { ref, watch, computed } from 'vue';
import { useVuelidate } from '@vuelidate/core';
import { required, helpers } from '@vuelidate/validators';
import ErrorAlert from '@/MyComponents/FormErrorAlert.vue';

const props = defineProps({
    form: Object
})
const emit = defineEmits(['update:modelValue']);

const localForm = ref({ ...props.form }); 

const rules = computed(() => ({
    first_name: {
        required: helpers.withMessage('First name field is required', required), 
    },
    last_name: {
        required: helpers.withMessage('Last name field is required', required), 
    }
}));

const v$ = useVuelidate(rules, props.form);

const validate = async () => {
  const result = await v$.value.$validate();
  emit('update:modelValue', localForm);
  return result;
};

// Emit updates to the parent when data changes
watch(
  () => props.form,
  (newVal) => {
    localForm.value = {...newVal};
  },
  { deep: true }
);

defineExpose({ validate });
</script>