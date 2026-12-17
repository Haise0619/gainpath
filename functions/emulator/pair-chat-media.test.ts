import {beforeAll,afterAll,expect,it} from 'vitest';
import {initializeTestEnvironment,assertFails,assertSucceeds,type RulesTestEnvironment} from '@firebase/rules-unit-testing';
import {doc,setDoc} from 'firebase/firestore';
import {ref,uploadBytes,getBytes} from 'firebase/storage';
import {readFileSync} from 'node:fs';

let env:RulesTestEnvironment;
const projectId='demo-gainpath-chat-media',cid='a'.repeat(64),id='b'.repeat(64),org='chat-org';
const reservation=`orgs/${org}/coachingConversations/${cid}/chatMediaReservations/${id}`;
const staged=`orgs/${org}/pairChatMediaStaged/${cid}/${id}`,published=`orgs/${org}/pairChatMediaPublished/${cid}/${id}`;
const payload=new Uint8Array([1,2,3]);
const context=(uid:string)=>env.authenticatedContext(uid,{email_verified:true,auth_time:2000000000});
beforeAll(async()=>{
  if(process.env.GCLOUD_PROJECT!==projectId||process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:18135'||process.env.FIREBASE_STORAGE_EMULATOR_HOST!=='127.0.0.1:19235')throw Error('Use the isolated chat-media emulator config.');
  env=await initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:18135,rules:readFileSync('../firebase/firestore.rules','utf8')},storage:{host:'127.0.0.1',port:19235,rules:readFileSync(process.env.CHAT_MEDIA_RULES_PATH??'../firebase/storage.rules','utf8')}});
  await env.withSecurityRulesDisabled(async c=>{
    const db=c.firestore();await setDoc(doc(db,`orgs/${org}`),{status:'active'});
    for(const[uid,role]of [['media-member','member'],['media-coach','coach'],['media-outsider','member']]){
      await setDoc(doc(db,`users/${uid}`),{organizationId:org});
      await setDoc(doc(db,`orgs/${org}/members/${uid}`),{organizationId:org,status:'active',role,branchIds:['branch-1']});
    }
    await setDoc(doc(db,`orgs/${org}/branches/branch-1`),{status:'active'});
    await setDoc(doc(db,reservation),{status:'reserved',ownerUid:'media-member',memberId:'media-member',coachId:'media-coach',branchId:'branch-1',storagePath:staged,publishedPath:published,declaredType:'image/png',declaredBytes:3,expiresAtMillis:Date.now()+600000});
  });
});
afterAll(async()=>{await env?.cleanup()});
it('only the reserving participant may create the exact staged object',async()=>{
  await assertFails(uploadBytes(ref(context('media-outsider').storage(),staged),payload,{contentType:'image/png'}));
  await assertFails(uploadBytes(ref(context('media-member').storage(),staged),payload,{contentType:'video/mp4'}));
  await assertFails(uploadBytes(ref(context('media-member').storage(),staged),new Uint8Array([1]),{contentType:'image/png'}));
  await assertSucceeds(uploadBytes(ref(context('media-member').storage(),staged),payload,{contentType:'image/png'}));
  await assertFails(uploadBytes(ref(context('media-member').storage(),staged),payload,{contentType:'image/png'}));
  await assertFails(getBytes(ref(context('media-coach').storage(),staged)));
});
it('published content is immutable and requires authenticated server download',async()=>{
  await assertFails(uploadBytes(ref(context('media-member').storage(),published),payload,{contentType:'image/jpeg'}));
  await env.withSecurityRulesDisabled(async c=>{
    await uploadBytes(ref(c.storage(),published),payload,{contentType:'image/jpeg'});
    await setDoc(doc(c.firestore(),reservation),{status:'finalized',ownerUid:'media-member',memberId:'media-member',coachId:'media-coach',branchId:'branch-1',publishedPath:published,attachment:{storagePath:published,mimeType:'image/jpeg',byteLength:3}});
  });
  await assertFails(getBytes(ref(context('media-member').storage(),published)));
  await assertFails(getBytes(ref(context('media-coach').storage(),published)));
  await assertFails(getBytes(ref(context('media-outsider').storage(),published)));
  await env.withSecurityRulesDisabled(async c=>setDoc(doc(c.firestore(),`orgs/${org}/members/media-member`),{organizationId:org,status:'suspended',role:'member'}));
  await assertFails(getBytes(ref(context('media-member').storage(),published)));
  await env.withSecurityRulesDisabled(async c=>setDoc(doc(c.firestore(),`orgs/${org}/members/media-coach`),{organizationId:org,status:'active',role:'coach',branchIds:['other']}));
  await assertFails(getBytes(ref(context('media-coach').storage(),published)));
});
it('clients cannot forge reservation documents or arbitrary object paths',async()=>{
  await assertFails(setDoc(doc(context('media-outsider').firestore(),reservation),{ownerUid:'media-outsider'}));
  await assertFails(uploadBytes(ref(context('media-outsider').storage(),staged+'x'),payload,{contentType:'image/png'}));
});
