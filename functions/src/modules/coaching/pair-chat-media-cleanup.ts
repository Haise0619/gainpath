import type {ChatMediaObjects} from './pair-chat-media';

export async function cleanupChatMediaObjects(objects:ChatMediaObjects,path:string,r:Record<string,unknown>,now:number):Promise<boolean>{
  const match=/^orgs\/([A-Za-z0-9_-]+)\/coachingConversations\/([a-f0-9]{64})\/chatMediaReservations\/([a-f0-9]{64})$/.exec(path);
  if(!match||!Number.isSafeInteger(r.cleanupAtMillis)||Number(r.cleanupAtMillis)>now-3600000)return false;
  const staged=`orgs/${match[1]}/pairChatMediaStaged/${match[2]}/${match[3]}`,published=`orgs/${match[1]}/pairChatMediaPublished/${match[2]}/${match[3]}`;
  if(r.storagePath!==staged||r.publishedPath!==published||!['reserved','cancelled','finalized'].includes(String(r.status)))return false;
  if(r.status==='reserved'&&(!Number.isSafeInteger(r.expiresAtMillis)||Number(r.expiresAtMillis)>now-3600000))return false;
  await objects.remove(staged);
  if(r.status!=='finalized')await objects.remove(published);
  return true;
}
