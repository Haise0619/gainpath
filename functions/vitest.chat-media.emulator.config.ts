import {defineConfig} from 'vitest/config';
export default defineConfig({test:{include:['emulator/pair-chat-media.test.ts'],fileParallelism:false,testTimeout:20000,hookTimeout:30000}});
