<template>
    <button @click="toggleLike" :disabled="isMyPost" class="relative focus:outline-none">
        <span class="sr-only">{{ isLiked ? 'Unlike' : 'Like' }}</span>
        <div class="relative">
            <BsHeartFill v-if="props.isLiked" class="w-4 h-4 opacity-100 text-violet-700 transform scale-105 transition-all duration-2000 ease-in-out" />
            <BsHeart v-else class="w-4 h-4 opacity-100 transform scale-100 transition-all duration-500 ease-in-out" />
        </div>
    </button>
</template>

<script setup>
    import { defineEmits } from 'vue';
    import { BsHeartFill, BsHeart } from '@kalimahapps/vue-icons';

    const props = defineProps({
        model: Object,
        modelType: String,
        isLiked: Boolean,
        isMyPost: Boolean
    })

    const emit = defineEmits(['post-like-toggled', 'comment-like-toggled']); 
    
    const toggleLike = () => {
        axios.post('/toggle-like', {
            model: props.model.id,
            type: props.modelType
        }).then((res) => {
            if(props.modelType == 'post'){
                emit('post-like-toggled', res.data);
            }else{
                emit('comment-like-toggled', res.data.message);
            }
            // console.log(res.data)
    }).catch((err) => {
            // console.log(err)
    })
    };
</script>