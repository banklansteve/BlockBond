<template>
    <GenLayout>
        <div class="w-full md:w-1/2 lg:w-1/3 mx-auto">
            <div class="flex flex-col items-center justify-center h-screen">
                <div class="max-w-lg w-full p-6 bg-white rounded-2xl shadow-md">
                    <h2 class="text-2xl text-primary font-semibold mb-4 text-center">Verify Your Location</h2>
                    <div class="mb-6 text-lg leading-normal text-left">We’re committed to making sure the app is a safe space for everyone. To help us keep things secure, we ask that you verify your location by enabling your device’s Location services and clicking the button below.</div>
                    <!-- <button class="px-6 py-2.5 rounded-full bg-primary text-white shadow-md text-sm hover:bg-primary_var hover:shadow-xl transition-all ease-in-out duration-300">Verify Postcode</button> -->
                    <div class="py-3 px-2 text-center">
                        <RoundedPryBtn @click="verifyLocation">Verify Postcode</RoundedPryBtn>
                    </div>
                    <div v-if="isVerifying" class="mt-4 text-center">
                        <p>Verifying your location...</p>
                    </div>

                    <div v-if="errorMessage" class="mt-4 text-red-600 text-center">
                        <p>{{ errorMessage }}</p>
                    </div>
                </div>
            </div>
        </div>
    </GenLayout>
</template>

<script setup>
import { ref } from 'vue';
import GenLayout from '@/Layouts/GenLayout.vue';
import RoundedPryBtn from '@/MyComponents/RoundedPryBtn.vue';

// states
const isVerifying = ref(false)
const errorMessage = ref(null)

// methods
const verifyLocation = () => {
    if (!navigator.geolocation) {
        errorMessage.value = "Geolocation is not supported by your browser.";
        return;
    }

    isVerifying.value = true;
    errorMessage.value = null;

    navigator.geolocation.getCurrentPosition(
        async (position) => {
        const { latitude, longitude } = position.coords;
        
        axios.post('/verify-location', {
            latitude,longitude
        }).then((res) => {
            isVerifying.value = false;
            console.log(res.data)
        }).catch((err) => {
            console.log(res)
            isVerifying.value = false;
            errorMessage.value = "An error occurred while verifying your location. Please try again.";
        })
    },
    // (error) => {
    //     isVerifying.value = false;
    //     errorMessage.value = "Unable to retrieve your location. Please ensure location access is granted.";
    // }

    //     try {
    //         const response = await axios.post('/api/verify-location', {
    //             latitude,longitude
    //         });

    //         if (response.data.success) {
    //             alert("Your location has been verified and your postcode is updated.");
    //         } else {
    //             errorMessage.value = "Location verification failed. Please try again.";
    //         }
    //     } catch (error) {
    //         errorMessage.value = "An error occurred while verifying your location. Please try again.";
    //     } finally {
    //         isVerifying.value = false;
    //     }
    // },
    // (error) => {
    //     isVerifying.value = false;
    //     errorMessage.value = "Unable to retrieve your location. Please ensure location access is granted.";
    // }
);
}
</script>