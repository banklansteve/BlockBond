
<template>
    <GenLayout>
        <div class="w-full md:w-1/2 min-h-screen mt-12 mx-auto">
            <div class="w-full mx-auto flex justify-center items-center">
                <div class="border border-gray-200 rouned-lg shadow-lg bg-white p-5">
                   <div class="text-2xl text-gray-700 font-semibold py-4 text-center">
                          Verify Your Location
                   </div>
                   <div class="text-base">
                        We’re committed to making sure the app is a safe space for everyone. To help us keep things secure, we ask that you input your postcode and pick your house address from the dropdown.
                   </div> 
                   <div class="w-full text-center p-3 mt-5">
                        <button :disabled="isVerifying" class="px-5 py-2.5 rounded-full border-transparent bg-primary text-sm text-white text-center hover:bg-primary_var focus:ring-2 focus:ring-primary_var focus:ring-offset-2 transition-all ease-in-out duration-300" @click="verifyPostcode">Verify Your Location</button>
                   </div>
                    <!-- Lorem ipsum dolor sit amet consectetur adipisicing elit. Temporibus, commodi? Ratione iure sint cupiditate unde facere porro est distinctio atque culpa, harum dolores rem et nisi sunt laborum incidunt odit.  -->
                </div>
                <!-- <div class="w-full text-3xl text-gray-700 text-center">Verify post code</div> -->
            </div>
        </div>
    </GenLayout>
</template>

<script setup>
import GenLayout from '@/Layouts/GenLayout.vue';
import { ref } from 'vue';
import { Inertia } from '@inertiajs/inertia';

const isVerifying = ref(false);
const errorMessage = ref(null);

const verifyPostcode = () => {
    isVerifying.value = true
    if (!navigator.geolocation) {
        errorMessage.value = "Geolocation is not supported by your browser.";
        return;
    }

    isVerifying.value = true;
    errorMessage.value = null;
    
    navigator.geolocation.getCurrentPosition(
        async (position) => {
            // const { latitude, longitude } = position.coords;
            try {
                const response = await axios.post('/verify-user-postcode', {
                    latitude: position.coords.latitude,
                    longitude: position.coords.longitude
                });
                if (response) {
                    console.log(response.data);
                    Inertia.visit(response.data.redirect, {
                        preserveState: false,
                    })
                }else {
                    console.log(response.data.message);
                }
            } catch (error) {
                console.log('Error updating the profile:', error.response?.data?.message || error.message);
            }
        }
    )
}

</script>
