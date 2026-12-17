import {downloadChatMedia} from '../src/modules/coaching/pair-chat-media-download';
import { beforeEach, expect, it } from 'vitest';
import sharp from 'sharp';
import { MemoryStore } from './memory-store';
import { seeds, now, start } from './booking-fixture';
import type { ConversationQuery, ConversationStore } from '../src/modules/coaching/pair-conversation-store';
import { pairConversation } from '../src/modules/coaching/pair-conversation-service';
import { chatMediaCommand, type ChatMediaObjects } from '../src/modules/coaching/pair-chat-media';

let memory: MemoryStore, store: ConversationStore, objects: ChatMediaObjects;
let files: Map<string,Buffer>, time:number, conversationId:string;
const auth=(uid='member-1')=>({uid,token:{email_verified:true}});
const command=(action:string,extra:object={},uid='member-1')=>chatMediaCommand(store,objects,auth(uid),{
  schemaVersion:3,organizationId:'org-1',peerId:uid==='member-1'?'coach-1':'member-1',conversationId,action,...extra},()=>time);
beforeEach(async()=>{
  memory=new MemoryStore();Object.entries(seeds).forEach(([p,d])=>memory.documents.set(p,structuredClone(d)));
  memory.documents.set('orgs/org-1/bookings/booking-1',{schemaVersion:1,organizationId:'org-1',bookingId:'booking-1',memberId:'member-1',coachId:'coach-1',branchId:'branch-1',requestId:'booking-1',createdBy:'member-1',createdAtMillis:now,startAtMillis:start,endAtMillis:start+3600000,durationMinutes:60,status:'confirmed',holdExpiresAtMillis:now+900000,localDate:new Date(start+28800000).toISOString().slice(0,10),timeZone:'Asia/Kuala_Lumpur',policyVersion:'booking-v1'});
  store={transact:work=>memory.transact(tx=>work({...tx,query:async(q:ConversationQuery)=>{
    let rows=[...memory.documents].filter(([p])=>p.startsWith(q.collection+'/')&&!p.slice(q.collection.length+1).includes('/')).map(([p,data])=>({id:p.split('/').at(-1)!,data}));
    const value=(r:typeof rows[number],k:string):any=>k==='__name__'?r.id:r.data[k];
    for(const [k,op,v]of q.filters??[])rows=rows.filter(r=>op==='=='?value(r,k)===v:op==='<'?value(r,k)<(v as any):value(r,k)<=(v as any));
    const order=q.order??[['__name__','asc']];rows.sort((a,b)=>{for(const[k,dir]of order){const x=value(a,k),y=value(b,k);if(x!==y)return(x<y?-1:1)*(dir==='asc'?1:-1)}return 0});
    return rows.slice(0,q.limit);
  }}))};
  time=now;files=new Map();objects={read:async p=>{if(!files.has(p))throw Error('missing');return{bytes:files.get(p)!,generation:'1'}},publish:async(p,b)=>{if(files.has(p)&&!files.get(p)!.equals(b))throw Error('immutable');files.set(p,b)},remove:async p=>{files.delete(p)}};
  conversationId=(await pairConversation(store,auth(),{schemaVersion:2,organizationId:'org-1',peerId:'coach-1'},()=>time)).conversationId;
});
async function reserved(requestId='photo'){
  const bytes=await sharp({create:{width:8,height:6,channels:3,background:'#aabbcc'}}).png().toBuffer();
  const result=await command('reserve',{requestId,declaredType:'image/png',declaredBytes:bytes.length});
  files.set(result.storagePath as string,bytes);return result;
}
it('reserves immutable scoped uploads and conflicts on changed retry metadata',async()=>{
  const r=await reserved();
  expect(await command('reserve',{requestId:'photo',declaredType:'image/png',declaredBytes:files.get(r.storagePath as string)!.length})).toEqual(r);
  await expect(command('reserve',{requestId:'photo',declaredType:'video/mp4',declaredBytes:50})).rejects.toMatchObject({code:'already-exists'});
  await expect(command('reserve',{requestId:'evil',declaredType:'image/svg+xml',declaredBytes:50})).rejects.toMatchObject({name:'InputValidationError'});
});
it('finalizes once with unread accounting and keeps legacy readers compatible',async()=>{
  const r=await reserved();
  const sent=await command('finalize',{reservationId:r.reservationId,caption:'Training form'});
  expect(sent.page).toMatchObject({schemaVersion:3,messages:[{text:'Training form',attachment:{kind:'image',mimeType:'image/jpeg',width:8,height:6}}]});
  await command('finalize',{reservationId:r.reservationId,caption:'Training form'});
  const legacy=await pairConversation(store,auth('coach-1'),{schemaVersion:2,organizationId:'org-1',peerId:'member-1'},()=>time);
  expect(legacy.messages).toHaveLength(1);expect(legacy.messages[0].text).toContain('[Photo]');expect(legacy.messages[0]).not.toHaveProperty('attachment');expect(legacy.unreadCount).toBe(1);
  await expect(command('finalize',{reservationId:r.reservationId,caption:'Changed'})).rejects.toMatchObject({code:'already-exists'});
});
it('rechecks membership, counterparty/window and actual bytes at finalization',async()=>{
  const r=await reserved();
  memory.documents.set('orgs/org-1/members/member-1',{...memory.documents.get('orgs/org-1/members/member-1'),status:'suspended'});
  await expect(command('finalize',{reservationId:r.reservationId})).rejects.toMatchObject({code:'permission-denied'});
  memory.documents.set('orgs/org-1/members/member-1',{...memory.documents.get('orgs/org-1/members/member-1'),status:'active'});
  time=start+3600000+48*3600000;
  await expect(command('finalize',{reservationId:r.reservationId})).rejects.toMatchObject({code:'failed-precondition'});
  expect([...memory.documents.keys()].filter(p=>p.includes('/messages/'))).toHaveLength(0);
});
it('rejects another participant reservation and mismatched object bytes',async()=>{
  const r=await reserved();
  await expect(command('finalize',{reservationId:r.reservationId},'coach-1')).rejects.toMatchObject({code:'permission-denied'});
  files.set(r.storagePath as string,Buffer.from('fake image'));
  await expect(command('finalize',{reservationId:r.reservationId})).rejects.toMatchObject({name:'InputValidationError'});
});
it('does not publish when the send window closes while validating an upload',async()=>{
  const r=await reserved();const publish=objects.publish;
  objects.publish=async(...args)=>{await publish(...args);time=start+3600000+48*3600000;};
  await expect(command('finalize',{reservationId:r.reservationId})).rejects.toMatchObject({code:'failed-precondition'});
  expect([...memory.documents.keys()].filter(p=>p.includes('/messages/'))).toHaveLength(0);
});
it('cancels unpublished uploads and bounds reservation quotas',async()=>{
  const r=await reserved();await command('cancel',{reservationId:r.reservationId});
  await expect(command('finalize',{reservationId:r.reservationId})).rejects.toMatchObject({code:'failed-precondition'});
  for(let i=0;i<3;i++)await reserved('next-'+i);
  await expect(reserved('over-quota')).rejects.toMatchObject({code:'resource-exhausted'});
});

it('private download returns bounded bytes only to currently authorized participants',async()=>{
 const r=await reserved();await command('finalize',{reservationId:r.reservationId,caption:''});
 const input={schemaVersion:3,organizationId:'org-1',conversationId,reservationId:r.reservationId,offset:0};
 let reads=0;const read=async(p:string,start:number,end:number)=>{reads++;return files.get(p)!.subarray(start,end+1)};
 const result=await downloadChatMedia(store,auth(),input,read,()=>time);
 expect(Buffer.from(result.bytes,'base64').length).toBe(result.totalBytes);expect(reads).toBe(1);
 await expect(downloadChatMedia(store,auth('outsider'),input,read,()=>time)).rejects.toMatchObject({code:'permission-denied'});
 await expect(downloadChatMedia(store,auth(),{...input,offset:1},read,()=>time)).rejects.toMatchObject({code:'invalid-argument'});
 memory.documents.set('users/member-1',{organizationId:'org-1',accountLifecycle:{state:'active',revocationPending:false,sessionNotBeforeSeconds:10}});
 await expect(downloadChatMedia(store,{uid:'member-1',token:{email_verified:true,auth_time:9}},input,read,()=>time)).rejects.toMatchObject({code:'permission-denied'});
 memory.documents.set('users/member-1',{organizationId:'org-1'});
 memory.documents.set('orgs/org-1/members/member-1',{organizationId:'org-1',status:'suspended',role:'member'});
 await expect(downloadChatMedia(store,auth(),input,read,()=>time)).rejects.toBeDefined();expect(reads).toBe(1);
});
