import {createHash} from 'node:crypto';
import {requireVerifiedEmail} from '../../platform/auth-context';
import {DomainError} from '../../platform/errors';
import {requiredIdentifier,InputValidationError} from '../../platform/validation';
import {keyOf} from '../../platform/idempotency';
import {allowed,object} from './coach-availability-contracts';
import {pairConversation,type PairResponse} from './pair-conversation-service';
import type {ConversationStore,ConversationTransaction} from './pair-conversation-store';
import {validateChatMedia,CHAT_IMAGE_LIMIT,CHAT_VIDEO_LIMIT} from './pair-chat-media-validation';
import {storedChatAttachment,type ChatAttachment} from './pair-chat-media-types';

export interface ChatMediaObjects {
  read(path:string,limit:number):Promise<{bytes:Buffer;generation:string}>;
  publish(path:string,bytes:Buffer,mimeType:string,sourceHash:string):Promise<void>;
  remove(path:string):Promise<void>;
}
interface Result {schemaVersion:3;reservationId?:string;storagePath?:string;expiresAtMillis?:number;page?:PairResponse;cancelled?:boolean}
const fail=()=>new DomainError('failed-precondition','This upload expired or chat became read-only. Select the attachment again when chat is available.');

export async function chatMediaCommand(store:ConversationStore,objects:ChatMediaObjects,
  auth:{uid:string;token:Record<string,unknown>}|undefined,raw:unknown,clock=Date.now):Promise<Result>{
  requireVerifiedEmail(auth);
  const input=object(raw),action=input.action;
  if(input.schemaVersion!==3||!['reserve','finalize','cancel'].includes(String(action)))throw new InputValidationError('Unsupported media action.');
  allowed(input,['schemaVersion','organizationId','conversationId','peerId','action',...(action==='reserve'?['requestId','declaredType','declaredBytes']:['reservationId',...(action==='finalize'?['caption']:[])])]);
  const org=requiredIdentifier(input.organizationId,'organizationId'),peer=requiredIdentifier(input.peerId,'peerId'),uid=requiredIdentifier(auth!.uid,'actorId');
  const cid=requiredIdentifier(input.conversationId,'conversationId');
  const id=action==='reserve'?keyOf('chatMedia',uid,requiredIdentifier(input.requestId,'requestId')):requiredIdentifier(input.reservationId,'reservationId');
  if(!/^[a-f0-9]{64}$/.test(id)||!/^[a-f0-9]{64}$/.test(cid))throw new InputValidationError('Invalid attachment identity.');
  const root=`orgs/${org}/coachingConversations/${cid}`,reservationPath=`${root}/chatMediaReservations/${id}`;
  const staged=`orgs/${org}/pairChatMediaStaged/${cid}/${id}`,published=`orgs/${org}/pairChatMediaPublished/${cid}/${id}`;
  const now=clock();if(!Number.isSafeInteger(now)||now<=0)throw new InputValidationError('Invalid server time.');
  const caption=input.caption===undefined?'':typeof input.caption==='string'?input.caption.trim():null;
  if(caption===null||caption.length>500)throw new InputValidationError('Caption must be at most 500 characters.');
  async function authorize(tx:ConversationTransaction){
    const user=await tx.get(`users/${uid}`),lifecycle=user?.accountLifecycle as Record<string,unknown>|undefined;
    if(lifecycle&&(lifecycle.state!=='active'||lifecycle.revocationPending!==false||!Number.isSafeInteger(lifecycle.sessionNotBeforeSeconds)||Number(auth!.token.auth_time)<Number(lifecycle.sessionNotBeforeSeconds)||!Number.isSafeInteger(auth!.token.auth_time)))throw new DomainError('permission-denied','Your account session changed. Sign in again.');
    const page=await pairConversation({transact:work=>work(tx)},auth,{schemaVersion:2,organizationId:org,peerId:peer},clock,{includeMedia:true});
    if(page.conversationId!==cid)throw new DomainError('permission-denied','Conversation scope changed.');
    return page;
  }
  function own(r:Record<string,unknown>|undefined){
    if(!r||r.ownerUid!==uid||r.peerId!==peer||r.conversationId!==cid||r.storagePath!==staged)throw new DomainError('permission-denied','Attachment unavailable to this participant.');
    return r;
  }
  if(action==='reserve'){
    const mime=input.declaredType,bytes=input.declaredBytes;
    if(typeof mime!=='string'||!['image/jpeg','image/png','image/webp','video/mp4'].includes(mime)||!Number.isSafeInteger(bytes)||Number(bytes)<=0||Number(bytes)>(mime==='video/mp4'?CHAT_VIDEO_LIMIT:CHAT_IMAGE_LIMIT))throw new InputValidationError('Unsupported file type or attachment size.');
    const fingerprint=keyOf(uid,peer,cid,mime,String(bytes));
    return store.transact(async tx=>{
      const page=await authorize(tx),existing=await tx.get(reservationPath);
      if(existing){own(existing);if(existing.fingerprint!==fingerprint)throw new DomainError('already-exists','Upload request already used for a different file.');if(existing.status!=='reserved'||Number(existing.expiresAtMillis)<=now)throw fail();return{schemaVersion:3,reservationId:id,storagePath:staged,expiresAtMillis:Number(existing.expiresAtMillis)};}
      if(!page.canSend||!page.context)throw fail();
      const booking=await tx.get(`orgs/${org}/bookings/${page.context.bookingId}`);
      if(typeof booking?.branchId!=='string')throw fail();
      const quotaPath=`orgs/${org}/pairChatMediaQuotas/${uid}`,quota=await tx.get(quotaPath),day=new Date(now).toISOString().slice(0,10);
      const daily=quota?.day===day?Number(quota.bytes):0,requests=quota?.day===day?Number(quota.requests):0;
      const bucket=Number(quota?.windowStart??0),within=now-bucket<600000,burst=within?Number(quota?.burst??0):0;
      if(daily+Number(bytes)>200*1024*1024||requests>=40||burst>=4)throw new DomainError('resource-exhausted','Attachment limit reached. Wait a few minutes before sending another file.');
      const expiresAtMillis=Math.min(now+15*60000,page.context.followUpUntilMillis??Number.MAX_SAFE_INTEGER);
      tx.create(reservationPath,{schemaVersion:3,status:'reserved',ownerUid:uid,peerId:peer,conversationId:cid,memberId:page.memberId,coachId:page.coachId,branchId:booking.branchId,storagePath:staged,publishedPath:published,declaredType:mime,declaredBytes:bytes,fingerprint,createdAtMillis:now,expiresAtMillis,cleanupAtMillis:expiresAtMillis});
      tx.set(quotaPath,{day,bytes:daily+Number(bytes),requests:requests+1,windowStart:within?bucket:now,burst:burst+1});
      return{schemaVersion:3,reservationId:id,storagePath:staged,expiresAtMillis};
    });
  }
  const reservation=await store.transact(async tx=>{
    const r=own(await tx.get(reservationPath)),page=await authorize(tx);
    if(r.status==='finalized'){
      if(action==='cancel')throw fail();
      if(r.caption!==caption)throw new DomainError('already-exists','This attachment was already sent with another caption.');
      return{record:r,replay:page};
    }
    if(r.status!=='reserved'||Number(r.expiresAtMillis)<=now||action==='finalize'&&!page.canSend)throw fail();
    if(action==='cancel')tx.set(reservationPath,{...r,status:'cancelled',cleanupAtMillis:now+3600000});
    return{record:r,replay:undefined};
  });
  if(reservation.replay)return{schemaVersion:3,page:reservation.replay};
  if(action==='cancel'){
    // Only generated, unpublished object identities are eligible for cleanup.
    await Promise.allSettled([objects.remove(staged),objects.remove(published)]);
    return{schemaVersion:3,cancelled:true};
  }
  let downloaded:{bytes:Buffer;generation:string};
  try{downloaded=await objects.read(staged,Number(reservation.record.declaredBytes));}catch{throw new DomainError('unavailable','Upload could not be read. Retry the same attachment.');}
  if(downloaded.bytes.length!==reservation.record.declaredBytes)throw new InputValidationError('Uploaded file size does not match the reservation.');
  const validated=await validateChatMedia(downloaded.bytes,String(reservation.record.declaredType));
  const attachment:ChatAttachment=storedChatAttachment({id,kind:validated.kind,storagePath:published,mimeType:validated.mimeType,byteLength:validated.bytes.length,width:validated.width,height:validated.height,...(validated.durationMillis?{durationMillis:validated.durationMillis}:{})});
  await objects.publish(published,validated.bytes,validated.mimeType,createHash('sha256').update(validated.bytes).digest('hex'));
  const page=await store.transact(async tx=>{
    const r=own(await tx.get(reservationPath));
    // Reads and publishing are separate; current eligibility is checked again here.
    const current=await authorize(tx);
    if(r.status==='finalized'){if(r.caption!==caption)throw new DomainError('already-exists','Attachment caption conflict.');return current;}
    if(r.status!=='reserved'||Number(r.expiresAtMillis)<=clock()||!current.canSend)throw fail();
    const sent=await pairConversation({transact:work=>work(tx)},auth,{schemaVersion:2,organizationId:org,peerId:peer,requestId:keyOf('chatMediaSend',id),text:caption||(attachment.kind==='image'?'[Photo]':'[Video]'),markRead:true},clock,{includeMedia:true,attachment});
    tx.set(reservationPath,{...r,status:'finalized',caption,attachment,sourceGeneration:downloaded.generation,finalizedAtMillis:clock(),cleanupAtMillis:clock()+3600000});
    return sent;
  });
  // Failure to remove a staged copy must not turn a committed message into a failed send.
  await objects.remove(staged).catch(()=>undefined);
  return{schemaVersion:3,page};
}
