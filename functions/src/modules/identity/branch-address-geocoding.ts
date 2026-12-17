import { createHash, randomUUID } from 'node:crypto';
import { DomainError } from '../../platform/errors';
import { requireVerifiedEmail } from '../../platform/auth-context';
import { requiredIdentifier } from '../../platform/validation';
import type { DocumentData, DocumentStore, TransactionPort } from '../../platform/firestore/store';
import { currentBookingMembership, requireBookingOrganization } from '../coaching/booking-validation';

type Actor = {uid:string;token:Record<string,unknown>} | undefined;
export interface BranchAddressMatch {id:string; label:string;latitude:number;longitude:number}
const leasePath='system/branchGeocoding/leases/current';
const broad=new Set(['country','state','region','county','city','town','village','municipality','postcode','suburb','quarter','district']);
const fail=(code:'invalid-argument'|'permission-denied'|'resource-exhausted'|'unavailable',message:string)=>new DomainError(code,message);

export async function lookupBranchAddress(store:DocumentStore,auth:Actor,raw:DocumentData,fetcher:typeof fetch=fetch,clock=Date.now){
 requireVerifiedEmail(auth);
 const org=requiredIdentifier(raw.organizationId,'organizationId');
 const address=raw.address;
 if(!address||typeof address!=='object'||Array.isArray(address))throw fail('invalid-argument','Enter a public branch street address.');
 const a=address as DocumentData;
 const keys=['street','postalCode','city','state','country'];
 if(Object.keys(a).some(k=>!keys.includes(k))||keys.some(k=>a[k]!==undefined&&(typeof a[k]!=='string'||String(a[k]).length>1000))||typeof a.street!=='string'||a.street.trim().length<4)throw fail('invalid-argument','Enter a complete public branch street address.');
 const parts:string[]=[];
 for(const key of keys){const value=String(a[key]??'').trim();if(value&&!parts.flatMap(p=>p.split(/[,\n]/)).some(p=>p.trim().toLowerCase()===value.toLowerCase()))parts.push(value);}
 const query=parts.join(', ');
 if(query.length>1500)throw fail('invalid-argument','Shorten the branch address.');
 const endpoint=process.env.BRANCH_GEOCODING_SEARCH_URL||'https://nominatim.openstreetmap.org/search';
 const url=new URL(endpoint);
 if(url.protocol!=='https:'||url.username||url.password)throw fail('unavailable','Address lookup is not configured.');
 url.search=new URLSearchParams({q:query,format:'jsonv2',limit:'5',addressdetails:'1'}).toString();
 const countryCodes:Record<string,string>={malaysia:'my',my:'my',singapore:'sg',indonesia:'id',thailand:'th',brunei:'bn'};
 const countryCode=countryCodes[String(a.country??'').trim().toLowerCase()];if(countryCode)url.searchParams.set('countrycodes',countryCode);
 const key=createHash('sha256').update(endpoint+'\n'+query.toLowerCase()).digest('hex');
 const cachePath=`orgs/${org}/branchAddressLookups/${key}`,owner=randomUUID();
 const authorize=async(tx:TransactionPort)=>{await requireBookingOrganization(tx,org);if((await currentBookingMembership(tx,org,auth!.uid)).role!=='admin')throw fail('permission-denied','Admin access is required.');};
 const cached=await store.transact(async tx=>{
  await authorize(tx);
  const cache=await tx.get(cachePath),lease=await tx.get(leasePath),now=clock();
  if(cache&&Number(cache.expiresAtMillis)>now&&Array.isArray(cache.matches))return cache.matches as BranchAddressMatch[];
  if(Number(lease?.leaseUntilMillis??0)>now||Number(lease?.nextAllowedAtMillis??0)>now)throw fail('resource-exhausted','Address lookup is busy. Wait a moment and try again.');
  tx.set(leasePath,{owner,leaseUntilMillis:now+60000,nextAllowedAtMillis:now+60000});
  return null;
 });
 if(cached)return {query,matches:cached,provider:'OpenStreetMap / Nominatim',cached:true};
 let matches:BranchAddressMatch[]|undefined;
 try{
  const response=await fetcher(url.toString(),{headers:{'User-Agent':'GainPathAdmin/1.0 (https://gainpath-0619.web.app; branch address lookup)','Accept':'application/json'},signal:AbortSignal.timeout(12000),redirect:'error'});
  if(!response.ok||Number(response.headers.get('content-length'))>262144)throw fail('unavailable','Address lookup is temporarily unavailable. Try again later.');
  const text=await response.text();if(Buffer.byteLength(text)>262144)throw fail('unavailable','Address lookup returned an invalid response.');
  const data:unknown=JSON.parse(text);if(!Array.isArray(data))throw fail('unavailable','Address lookup returned an invalid response.');
  matches=data.slice(0,5).flatMap((item:unknown)=>{
   if(!item||typeof item!=='object')return [];
   const r=item as Record<string,unknown>,latitude=Number(r.lat),longitude=Number(r.lon);
   if(broad.has(String(r.addresstype))||(typeof r.lat!=='string'&&typeof r.lat!=='number')||(typeof r.lon!=='string'&&typeof r.lon!=='number')||String(r.lat).trim()===''||String(r.lon).trim()===''||!Number.isFinite(latitude)||!Number.isFinite(longitude)||Math.abs(latitude)>90||Math.abs(longitude)>180||typeof r.display_name!=='string'||!r.display_name.trim()||r.display_name.length>1000)return [];
   return [{id:String(r.place_id??`${latitude},${longitude}`),label:r.display_name,latitude,longitude}];
  });
 }catch(error){if(error instanceof DomainError)throw error;throw fail('unavailable','Address lookup could not complete. Try again or refine the address.');}
 finally{
  await store.transact(async tx=>{
   // Finish the shared lease even when the caller loses access during lookup.
   const lease=await tx.get(leasePath);if(lease?.owner===owner)tx.set(leasePath,{owner:'',leaseUntilMillis:0,nextAllowedAtMillis:clock()+1100});
  });
 }
 return store.transact(async tx=>{
  await authorize(tx);
  tx.set(cachePath,{query,matches,provider:'OpenStreetMap / Nominatim',expiresAtMillis:clock()+30*86400000});
  return {query,matches:matches!,provider:'OpenStreetMap / Nominatim',cached:false};
 });
}
