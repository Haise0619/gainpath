import {expect,it} from 'vitest';
import {cleanupChatMediaObjects} from '../src/modules/coaching/pair-chat-media-cleanup';
import type {ChatMediaObjects} from '../src/modules/coaching/pair-chat-media';
const cid='a'.repeat(64),id='b'.repeat(64),now=200000000;
const path=`orgs/org/coachingConversations/${cid}/chatMediaReservations/${id}`;
const staged=`orgs/org/pairChatMediaStaged/${cid}/${id}`,published=`orgs/org/pairChatMediaPublished/${cid}/${id}`;
it('never removes the canonical object of a finalized message',async()=>{
  const removed:string[]=[];const objects={remove:async(p:string)=>{removed.push(p)}} as ChatMediaObjects;
  expect(await cleanupChatMediaObjects(objects,path,{status:'finalized',storagePath:staged,publishedPath:published,cleanupAtMillis:now-7200000},now)).toBe(true);
  expect(removed).toEqual([staged]);
});
it('cleans expired unpublished bytes only after the grace period and rejects arbitrary paths',async()=>{
  const removed:string[]=[];const objects={remove:async(p:string)=>{removed.push(p)}} as ChatMediaObjects;
  const record={status:'reserved',storagePath:staged,publishedPath:published,expiresAtMillis:now-7200000,cleanupAtMillis:now-7200000};
  expect(await cleanupChatMediaObjects(objects,path,{...record,expiresAtMillis:now+1000},now)).toBe(false);
  expect(await cleanupChatMediaObjects(objects,path,{...record,publishedPath:'other/private/data'},now)).toBe(false);
  expect(removed).toEqual([]);
  expect(await cleanupChatMediaObjects(objects,path,record,now)).toBe(true);
  expect(removed).toEqual([staged,published]);
});
