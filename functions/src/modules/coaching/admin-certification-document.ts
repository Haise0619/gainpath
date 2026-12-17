import {authorizeAdminReport} from '../analytics/admin-reporting';
import {DomainError} from '../../platform/errors';
import {requiredIdentifier} from '../../platform/validation';
import type {DocumentStore} from '../../platform/firestore/store';
type Actor=Parameters<typeof authorizeAdminReport>[1];
export type CertificationDownload=(path:string,generation:string)=>Promise<{bytes:Buffer;contentType:string}>;
export async function adminCertificationDocument(store:DocumentStore,actor:Actor|undefined,input:Record<string,unknown>,download:CertificationDownload){
 if(!actor)throw new DomainError('unauthenticated','Sign in to view certifications.');
 const org=requiredIdentifier(input.organizationId,'organizationId'),coach=requiredIdentifier(input.coachId,'coachId');
 const id=requiredIdentifier(input.certificationId,'certificationId');
 if(!/^[a-f0-9]{32}$/.test(id)||!Number.isSafeInteger(input.expectedRevision))throw new DomainError('invalid-argument','Reload the certification before opening it.');
 const path=`orgs/${org}/coachProfiles/${coach}/certifications/${id}`,storagePath=`orgs/${org}/coachCertifications/${coach}/${id}`;
 const check=()=>store.transact(async tx=>{
  await authorizeAdminReport(tx,actor,org);
  const cert=await tx.get(path);
  if(!cert)throw new DomainError('not-found','Certification not found. Reload the list.');
  if(cert.revision!==input.expectedRevision)throw new DomainError('aborted','Certification changed. Reload before opening it.');
  const upload=cert.upload as {generation?:unknown;size?:unknown;contentType?:unknown}|undefined;
  if(cert.coachId!==coach||cert.id!==id||cert.storagePath!==storagePath||!upload||typeof upload.generation!=='string'||!/^\d+$/.test(upload.generation))throw new DomainError('failed-precondition','The certification upload needs review.');
  return upload.generation;
 });
 const generation=await check();
 let file:Awaited<ReturnType<CertificationDownload>>;
 try{file=await download(storagePath,generation);}catch(e){
  if(e instanceof DomainError)throw e;
  if(Number((e as {code?:unknown})?.code)===404)throw new DomainError('not-found','The uploaded document is missing. Ask the coach to upload it again.');
  throw new DomainError('unavailable','Could not read the private document. Retry shortly.');
 }
 const b=file.bytes,type=file.contentType;
 if(!b.length||b.length>5*1024*1024||!['application/pdf','image/jpeg','image/png'].includes(type))throw new DomainError('failed-precondition','Use a PDF, JPEG or PNG no larger than 5 MB.');
 const valid=type==='application/pdf'?b.subarray(0,5).toString()==='%PDF-':type==='image/png'?b.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])):b[0]===255&&b[1]===216&&b[2]===255;
 if(!valid)throw new DomainError('failed-precondition','The uploaded document format does not match its file type.');
 if(await check()!==generation)throw new DomainError('aborted','Certification changed. Reload before opening it.');
 return {contentType:type,bytesBase64:b.toString('base64')};
}
