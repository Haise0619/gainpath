import {downloadChatMedia} from './pair-chat-media-download';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {getStorage} from 'firebase-admin/storage';
import {onCall} from 'firebase-functions/v2/https';
import {onSchedule} from 'firebase-functions/v2/scheduler';
import {requireCurrentLifecycleIdentity} from '../../platform/current-identity';
import {coachCommandError} from './coach-profile-callables';
import {FirestoreConversationStore} from './pair-conversation-store';
import {FirebaseChatMediaObjects} from './pair-chat-media-storage';
import {chatMediaCommand} from './pair-chat-media';
import {cleanupChatMediaObjects} from './pair-chat-media-cleanup';

export const pairChatMediaCommand=onCall({enforceAppCheck:true,region:'asia-southeast1',memory:'512MiB',timeoutSeconds:60,maxInstances:3,concurrency:1},async request=>{
  try{
    const auth=await requireCurrentLifecycleIdentity(request.auth,uid=>getAuth().getUser(uid));
    if(request.data?.action==='download'){
      return await downloadChatMedia(new FirestoreConversationStore(getFirestore()),auth,request.data,async(path,start,end)=>{const file=getStorage().bucket().file(path);const [metadata]=await file.getMetadata();const [bytes]=await getStorage().bucket().file(path,{generation:metadata.generation}).download({start,end,validation:false});return bytes;});
    }
    return await chatMediaCommand(new FirestoreConversationStore(getFirestore()),new FirebaseChatMediaObjects(getStorage().bucket()),auth,request.data);
  }catch(error){throw coachCommandError(error);}
});

/** Bounded TTL cleanup; finalized messages' canonical objects are never removed. */
export const cleanupPairChatMedia=onSchedule({schedule:'every 60 minutes',region:'asia-southeast1',memory:'256MiB',timeoutSeconds:120,maxInstances:1},async()=>{
  const db=getFirestore(),objects=new FirebaseChatMediaObjects(getStorage().bucket()),now=Date.now();
  // One-hour grace exceeds callable/upload completion time and prevents finalize races.
  const rows=await db.collectionGroup('chatMediaReservations').where('cleanupAtMillis','<=',now-3600000).orderBy('cleanupAtMillis','asc').limit(50).get();
  for(const row of rows.docs){
    const r=row.data();
    try{
      if(!await cleanupChatMediaObjects(objects,row.ref.path,r,now))continue;
      await db.runTransaction(async tx=>{
        const fresh=await tx.get(row.ref),current=fresh.data();
        if(!current||current.status!==r.status||current.cleanupAtMillis!==r.cleanupAtMillis)return;
        const {cleanupAtMillis:_,...rest}=current;
        tx.set(row.ref,{...rest,status:current.status==='reserved'?'expired':current.status,stagedCleanedAtMillis:now});
      });
    }catch{/* Retain cleanup marker for a later bounded retry. */}
  }
});
