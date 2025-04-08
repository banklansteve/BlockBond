<script setup>
import GuestLayout from '@/Layouts/MyGuestLayout.vue';
import InputError from '@/Components/InputError.vue';
import InputLabel from '@/Components/InputLabel.vue';
import PrimaryButton from '@/Components/PrimaryButton.vue';
import TextInput from '@/Components/TextInput.vue';
import { Head, useForm } from '@inertiajs/vue3';

defineProps({
    status: {
        type: String,
    },
});

const form = useForm({
    email: '',
});

const submit = () => {
    form.post(route('password.email'));
};
</script>

<template>
    <GuestLayout>
        <Head title="Forgot Password" />

        <div class="w-full h-full">
            <div class="mb-4 text-base text-gray-600">
                Uh-oh, forgot your password? Don’t worry, we've got you covered! Just enter your email, and we’ll send you a link to reset your password and get you back on track.
            </div>

            <div v-if="status" class="mb-4 font-medium text-sm text-green-600">
                {{ status }}
            </div>

            <form @submit.prevent="submit">
                <div>
                    <InputLabel for="email" value="Email" />

                    <TextInput
                        id="email"
                        type="email"
                        class="mt-1 block w-full"
                        v-model="form.email"
                        required
                        autofocus
                        autocomplete="username"
                    />

                    <InputError class="mt-2" :message="form.errors.email" />
                </div>

                <div class="flex items-center justify-center my-4 pt-4">
                    <button :class="{'opacity-25': form.processing }" :disabled="form.processing" class="px-5 py-2.5 rounded-md bg-primary text-white hover:bg-primary_var hover:shadow-lg transition-all ease-in-out duration-300">
                        Email Password Reset Link
                    </button>
                    <!-- <PrimaryButton :class="{ 'opacity-25': form.processing }" :disabled="form.processing">
                        Email Password Reset Link
                    </PrimaryButton> -->
                </div>
            </form>
        </div>
    </GuestLayout>
</template>
