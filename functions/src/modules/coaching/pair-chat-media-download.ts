import {DomainError} from '../../platform/errors';
import {requiredIdentifier} from '../../platform/validation';
import {pairConversation} from './pair-conversation-service';
import type {ConversationStore} from './pair-conversation-store';
import {storedChatAttachment} from './pair-chat-media-types';
export async function downloadChatMedia(store:ConversationStore,auth:{uid:string;token:Record<string,unknown>},input:Record<string,unknown>,read:(path:string,start:number,end:number)=>Promise<Buffer>,clock:()=>number=Date.now){
 const org=requiredIdentifier(input.organizationId,'organizationId'),cid=requiredIdentifier(input.conversationId,'conversationId'),id=requiredIdentifier(input.reservationId,'reservationId'),offset=input.offset;
 if(input.schemaVersion!==3||!Number.isSafeInteger(offset)||Number(offset)<0||Number(offset)%1048576!==0||! /^[a-f0-9]{64}$/.test(cid)||! /^[a-f0-9]{64}$/.test(id))throw new DomainError('invalid-argument','Invalid attachment request.');
 const a=await store.transact(async tx=>{
  const user=await tx.get(`users/${auth.uid}`),lifecycle=user?.accountLifecycle as Record<string,unknown>|undefined;
  if(lifecycle&&(lifecycle.state!=='active'||lifecycle.revocationPending!==false||!Number.isSafeInteger(lifecycle.sessionNotBeforeSeconds)||!Number.isSafeInteger(auth.token.auth_time)||Number(auth.token.auth_time)<Number(lifecycle.sessionNotBeforeSeconds)))throw new DomainError('permission-denied','Your account session changed. Sign in again.');
  const r=await tx.get(`orgs/${org}/coachingConversations/${cid}/chatMediaReservations/${id}`);
  if(!r||![r.memberId,r.coachId].includes(auth.uid))throw new DomainError('permission-denied','Attachment unavailable.');
  const peer=auth.uid===r.memberId?r.coachId:r.memberId;
  const page=await pairConversation({transact:work=>work(tx)},auth,{schemaVersion:2,organizationId:org,peerId:peer},clock,{includeMedia:true});
  if(page.conversationId!==cid||!r||r.status!=='finalized'||r.memberId!==page.memberId||r.coachId!==page.coachId)throw new DomainError('permission-denied','Attachment unavailable.');
  const member=await tx.get(`orgs/${org}/members/${auth.uid}`),branch=await tx.get(`orgs/${org}/branches/${r.branchId}`);
  if(auth.uid===r.coachId&&(!Array.isArray(member?.branchIds)||!member.branchIds.includes(r.branchId)||branch?.status!=='active'))throw new DomainError('permission-denied','Attachment unavailable.');
  const attachment=storedChatAttachment(r.attachment);
  if(attachment.storagePath!==`orgs/${org}/pairChatMediaPublished/${cid}/${id}`||Number(offset)>=attachment.byteLength)throw new DomainError('invalid-argument','Invalid attachment range.');
  return attachment;
 });
 const end=Math.min(a.byteLength,Number(offset)+1048576)-1,bytes=await read(a.storagePath,Number(offset),end);
 if(bytes.length!==end-Number(offset)+1)throw new DomainError('unavailable','Incomplete attachment.');
 return{schemaVersion:3,offset,totalBytes:a.byteLength,bytes:bytes.toString('base64')};
}
