<template>
    <GenLayout>
        <div class="w-full md:w-1/2 lg:w-1/3 mx-auto">
            <div class="flex flex-col items-center justify-center pt-12">
                <div class="max-w-lg w-full p-6 bg-white rounded-2xl shadow-md">
                    <h2 class="text-2xl text-primary font-semibold mb-4 text-center">Verify Your Location</h2>
                    <div class="mb-6 text-lg leading-normal text-left">We’re committed to making sure the app is a safe space for everyone. To help us keep things secure, we ask that you input your postcode and pick your house address from the dropdown. 
                       <p class="text-blue-700 font-semibold"> Please note that your exact address will not be shown to the public, as this is just for the purpose of verifying your address.</p>
                    </div>
                    <div class="max-w-lg w-full mx-auto">
                    </div>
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
import { ref, reactive } from 'vue';
import GenLayout from '@/Layouts/GenLayout.vue';
import RoundedPryBtn from '@/MyComponents/RoundedPryBtn.vue';
import { Inertia } from '@inertiajs/inertia';
import { useToast } from "vue-toastification";

// states
const isVerifying = ref(false)
const errorMessage = ref(null)
const addresses = ref([])
const toast = useToast();

const props = reactive({
    postcode: ''
})

// methods
// const fetchAddresses = () => {
//     if(props.postcode.length > 2){
//         const trimmedPc = props.postcode.replace(/\s+/g, "")
//         axios.get(`/get-addresses-in-postcode?query=${trimmedPc}`)
//         .then((res) => {
//             console.log(res.data)
//         })
//         // console.log(props.postcode)
//     }
// }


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
        // console.log(`Latitude: ${latitude}, Longitude: ${longitude}`);
        
        axios.post('/verify-user-location', {
            latitude: latitude,
            longitude: longitude
        }).then((res) => {
            console.log(res.data)
            // isVerifying.value = false;
            // const toast = useToast();
            // if(res.data.message == 'updated') {
            //     toast.success('Your location has been verified successfully')
             
            //     Inertia.visit('/', {
            //         method: 'get',
            //         preserveState: true,
            //         preserveScroll: true,
            //     })
            // }
        }).catch((err) => {
            // console.log(err)
            // isVerifying.value = false;
            // errorMessage.value = "An error occurred while verifying your location. Please try again.";
        })
    },
);
}
</script>