import {defineConfig} from 'vitest/config';
import {resolve} from 'node:path';
export default defineConfig({resolve:{alias:[{find:/^\.\.\/src\/(.*)$/,replacement:resolve('../build/chat-photo-flow-20261207/release/functions/lib')+'/$1.js'}]},test:{include:['test/pair-chat-media*.test.ts','test/pair-conversation.test.ts'],cache:false}});
