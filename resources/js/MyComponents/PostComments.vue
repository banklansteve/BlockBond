<template>
    <div class="ml-5 mt-7 w-full">
        <div v-for="comment in comments" :key="comment.id">
            <Comment :comment="comment" />
        </div>
    </div>
</template>

<script setup>
import Comment from '@/Components/Comment.vue';

const props = defineProps({
    comments: Array
})
</script>