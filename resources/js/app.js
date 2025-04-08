import './bootstrap';
import '../css/app.css';

import { createApp, h } from 'vue';
import { createInertiaApp } from '@inertiajs/vue3';
import { resolvePageComponent } from 'laravel-vite-plugin/inertia-helpers';
import { ZiggyVue } from '../../vendor/tightenco/ziggy';

import 'animate.css';

import Toast from "vue-toastification";
import "vue-toastification/dist/index.css";

const ToastOptions = {
        position: "top-right", 
        timeout: 3000, 
        closeOnClick: true, 
        closeButton: "button", 
        icon: true, 
}

const appName = import.meta.env.VITE_APP_NAME || 'Laravel';

createInertiaApp({
    title: (title) => `${title} - ${appName}`,
    resolve: (name) => resolvePageComponent(`./Pages/${name}.vue`, import.meta.glob('./Pages/**/*.vue')),
    setup({ el, App, props, plugin }) {
        const app = createApp({ render: () => h(App, props) })
        app.config.globalProperties.$filters = {
            price(value) {
                let val = value / 100
                let amount =  val.toLocaleString(undefined, {minimumFractionDigits:2, maximumFractionDigits:2});
                return amount;
            },
            truncate(string, value){
                if(string && string.length > value){
                    return string.substring(0, value) + "...";
                }else{
                    return string;
                }
            },
        }
        app.use(plugin)
        // return createApp({ render: () => h(App, props) })
            .use(ZiggyVue)
            .use(Toast, ToastOptions)
            .mount(el);
    },
    progress: {
        color: '#4B5563',
    },
});
