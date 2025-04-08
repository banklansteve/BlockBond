<template>
    <GenLayout>
        <div class="flex flex-col lg:flex-row min-h-screen mx-auto px-2">
            <div class="text-4xl text-gray-700">Check if postcode verification middleware works</div>
            <div class="mt-6 text-center mx-auto flex justify-center items-center w-full min-h-screen md:w-1/4">
                <button class="bg-teal-700 text-white px-6 py-2.5 rounded-lg border-transparent" @click="showToast">Show Toast</button>

            </div>
        </div>
    </GenLayout>
</template>

<script setup>
import GenLayout from '@/Layouts/GenLayout.vue';
import { onMounted } from 'vue'
import { useToast } from "vue-toastification";

const toast = useToast();

const showToast = () => {
    toast.success('Postcode verification middleware works')
}

      // Use it!
    //   toast("I'm a toast!");
// onMounted(() => {
//      toast.success('Postcode verification middleware works')
// })

</script>