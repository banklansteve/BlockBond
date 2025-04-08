<script setup>
import { computed } from 'vue';
import GuestLayout from '@/Layouts/MyGuestLayout.vue';
import PrimaryButton from '@/Components/PrimaryButton.vue';
import { Head, Link, useForm } from '@inertiajs/vue3';

const props = defineProps({
    status: {
        type: String,
    },
});

const form = useForm({});

const submit = () => {
    form.post(route('verification.send'));
};

const verificationLinkSent = computed(() => props.status === 'verification-link-sent');
</script>

<template>
    <GuestLayout>
        <Head title="Email Verification" />
        <div class="w-full h-full">
            <div class="text-3xl text-primary px-2 py-4 leading-normal mx-auto text-center">
                🎉 You've got our email! 🎉
            </div>
            <div class="mb-4 text-base text-gray-600">
                We're thrilled to have you on board! 🚀 Before diving in, let's make sure it's really you — please check your inbox and click the verification link we just sent.
                Haven't received the email? No worries! We're happy to send you another one.
            </div>
        </div>

        
        <div class="mb-4 font-medium text-base text-green-600" v-if="verificationLinkSent">
            A new verification link has been sent to the email address you provided during registration.
        </div>

        <form @submit.prevent="submit">
            <div class="mt-6 mb-4 flex items-center justify-between">
                <button :class="{'opacity-25': form.processing }" :disabled="form.processing" class="px-5 py-2.5 rounded-md bg-primary text-white hover:bg-primary_var hover:shadow-lg transition-all ease-in-out duration-300">
                    Resend Verification Email
                </button>
                <!-- <PrimaryButton :class="{ 'opacity-25': form.processing }" :disabled="form.processing">
                    Resend Verification Email
                </PrimaryButton> -->

                <Link
                    :href="route('logout')"
                    method="post"
                    as="button"
                    class="text-base text-gray-600 hover:text-gray-900 rounded-md focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500"
                    >Log Out</Link
                >
            </div>
        </form>
    </GuestLayout>
</template>
