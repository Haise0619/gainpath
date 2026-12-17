import { DomainError } from '../../platform/errors';
export interface ChatAttachment {
  id:string;kind:'image'|'video';storagePath:string;mimeType:string;byteLength:number;width:number;height:number;durationMillis?:number;
}
export function storedChatAttachment(raw:unknown):ChatAttachment {
  const a=raw as ChatAttachment;
  if(!a||typeof a!=='object'||!['image','video'].includes(a.kind)||!/^\w{64}$/.test(a.id)
    ||!/^orgs\/[A-Za-z0-9_-]+\/pairChatMediaPublished\/[a-f0-9]{64}\/[a-f0-9]{64}$/.test(a.storagePath)
    ||!Number.isSafeInteger(a.byteLength)||a.byteLength<=0||a.byteLength>50*1024*1024
    ||![a.width,a.height].every(v=>Number.isSafeInteger(v)&&v>0&&v<=4096)
    ||a.kind==='image'&&(a.mimeType!=='image/jpeg'||a.byteLength>10*1024*1024)
    ||a.kind==='video'&&(a.mimeType!=='video/mp4'||!Number.isSafeInteger(a.durationMillis)||a.durationMillis!<=0||a.durationMillis!>60000))
    throw new DomainError('failed-precondition','Attachment history requires review.');
  return {id:a.id,kind:a.kind,storagePath:a.storagePath,mimeType:a.mimeType,byteLength:a.byteLength,width:a.width,height:a.height,
    ...(a.kind==='video'?{durationMillis:a.durationMillis}: {})};
}
