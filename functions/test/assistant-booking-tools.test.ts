import { beforeEach, expect, it, vi } from 'vitest';
import { MemoryStore } from './memory-store';
import { seeds, now, start, eligibleCoach } from './booking-fixture';
import { AssistantBookingTools, validBookingToolArgs } from '../src/modules/chatbot/assistant-booking-tools';

let store: MemoryStore;
const auth={uid:'member-1',token:{email_verified:true}};
const make=(actor=auth)=>new AssistantBookingTools(store,actor,'org-1',async()=>['coach-1'],eligibleCoach,()=>now);
beforeEach(()=>{
 store=new MemoryStore();Object.entries(seeds).forEach(([p,d])=>store.documents.set(p,structuredClone(d)));
 Object.assign(store.documents.get('orgs/org-1/coaches/coach-1')!,{displayName:'Fixture Coach',consultationFeeMinor:12500,certificationVerified:true,approvedCertificationCount:1});
 store.documents.set('orgs/org-1/coachProfiles/coach-1/certificationState/current',{certificationVerified:true,approvedCount:1});
});
it('validates allowlisted tool arguments and never accepts user identity or mutation arguments',()=>{
 expect(validBookingToolArgs('list_coaches',{})).toBe(true);
 expect(validBookingToolArgs('get_coaching_options',{coachId:'coach-1',durationMinutes:60})).toBe(true);
 expect(validBookingToolArgs('get_coaching_options',{coachId:'coach-1',memberId:'someone'})).toBe(false);
 expect(validBookingToolArgs('execute_booking',{})).toBe(false);
});
it('lists scoped eligible Coaches and creates a genuine suggestion without reserving, charging or saving conversation',async()=>{
 const tools=make(),before=structuredClone([...store.documents]);
 const coaches=await tools.execute('list_coaches',{});
 expect(coaches).toMatchObject({items:[{coachId:'coach-1',name:'Fixture Coach'}]});
 await tools.execute('propose_booking',{coachId:'coach-1',localDate:'2026-10-02',durationMinutes:60,branchId:'branch-1',startAtMillis:start});
 expect(tools.suggestion).toMatchObject({coachId:'coach-1',localDate:'2026-10-02',startAtMillis:start,amountMinor:12500,currency:'MYR',requiresConfirmation:true});
 expect([...store.documents]).toEqual(before);
});
it('rejects unavailable slots, foreign ownership/scope and stale branch assignments',async()=>{
 await expect(make().execute('propose_booking',{coachId:'coach-1',localDate:'2026-10-02',durationMinutes:60,branchId:'branch-1',startAtMillis:start-3600000})).rejects.toBeDefined();
 store.documents.get('users/member-1')!.organizationId='elsewhere';
 await expect(make().execute('list_coaches',{})).rejects.toMatchObject({code:'permission-denied'});
});
it('finds actual tomorrow slots in the organization timezone without reserving anything',async()=>{
 const before=structuredClone([...store.documents]);
 const result=await make().availableCoaches({dayOffset:1});
 expect(result).toMatchObject({schemaVersion:1,localDate:'2026-10-02',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60});
 expect(result.items[0]).toMatchObject({coachId:'coach-1',name:'Fixture Coach',branchId:'branch-1',amountMinor:12500,startAtMillis:start});
 expect([...store.documents]).toEqual(before);
});
it('filters verified slots by the requested Coach name and branch', async () => {
 const matching = await make().availableCoaches({ dayOffset: 1, coachName: 'fixture', branchId: 'branch-1' });
 expect(matching.items[0]).toMatchObject({ coachId: 'coach-1', branchId: 'branch-1' });
 expect((await make().availableCoaches({ dayOffset: 1, coachName: 'another' })).items).toEqual([]);
 expect((await make().availableCoaches({ dayOffset: 1, branchId: 'branch-2' })).items).toEqual([]);
});
it('uses the organization calendar across UTC midnight and month-end, not the client date',async()=>{
 const late=Date.parse('2026-10-31T20:00:00Z');
 const tools=new AssistantBookingTools(store,auth,'org-1',async()=>[],eligibleCoach,()=>late);
 const result=await tools.availableCoaches({dayOffset:1});
 expect(result).toMatchObject({localDate:'2026-11-02',timeZone:'Asia/Kuala_Lumpur',items:[]});
 expect(Number.isFinite(result.expiresAtMillis)).toBe(true);expect(result.expiresAtMillis).toBe(late+300000);
});
it('does not call an eligible Coach available when that Coach has no actual slots',async()=>{
 for(const [path,value] of [...store.documents])if(path.includes('coach-1'))store.documents.set(path.replaceAll('coach-1','coach-2'),structuredClone(value));
 store.documents.delete('orgs/org-1/coachAvailability/coach-2/days/2026-10-02');
 const tools=new AssistantBookingTools(store,auth,'org-1',async()=>['coach-1','coach-2'],eligibleCoach,()=>now);
 const result=await tools.availableCoaches({dayOffset:1});
 expect(result.items.length).toBeGreaterThan(0);expect(result.items.every(row=>row.coachId==='coach-1')).toBe(true);
});

it('checks later directory pages before concluding that no requested Coach has slots',async()=>{
 const ids=Array.from({length:20},(_,i)=>`coach-page-${i}`);
 const tools=new AssistantBookingTools(store,auth,'org-1',async after=>after===ids[19]?['coach-1']:[...ids,'coach-1'],eligibleCoach,()=>now);
 const result=await tools.availableCoaches({dayOffset:1,coachName:'fixture'});
 expect(result.items[0]).toMatchObject({coachId:'coach-1',name:'Fixture Coach'});
 expect(result.nextAfterCoachId).toBeUndefined();
});
it('does not loop forever when a directory repeats its continuation page',async()=>{
 const tools=new AssistantBookingTools(store,auth,'org-1',async()=>Array.from({length:21},(_,i)=>`missing-${i}`),eligibleCoach,()=>now);
 const result=await tools.availableCoaches({dayOffset:1});
 expect(result.items).toEqual([]);expect(result.truncated).toBe(true);
 expect(tools.availabilityToolCalls).toBeLessThanOrEqual(5);
});

it('finds upcoming bookable Coaches when no slots remain today and preserves explicit-today scope',async()=>{
 const before=structuredClone([...store.documents]);
 const upcoming=await make().availableCoaches({upcoming:true} as any);
 expect(upcoming.localDate).toBe('2026-10-02');expect(upcoming.items[0]).toMatchObject({coachId:'coach-1',startAtMillis:start});
 const today=await make().availableCoaches({dayOffset:0});
 expect(today.localDate).toBe('2026-10-01');expect(today.items).toEqual([]);
 expect([...store.documents]).toEqual(before);
});
it('checks seven organization dates only and keeps eligible directory Coaches when there are no slots',async()=>{
 store.documents.delete('orgs/org-1/coachAvailability/coach-1/days/2026-10-02');
 const tools=make(),before=structuredClone([...store.documents]);
 const result=await tools.availableCoaches({upcoming:true} as any);
 expect(result).toMatchObject({items:[],searchedFromLocalDate:'2026-10-01',searchedThroughLocalDate:'2026-10-07',truncated:false});
 expect(tools.availabilityToolCalls).toBe(8);
 expect((tools as any).availabilityDirectory).toEqual([expect.objectContaining({coachId:'coach-1',name:'Fixture Coach'})]);
 expect([...store.documents]).toEqual(before);
});
it('does not shift an explicit date even if an internal upcoming flag is supplied',async()=>{
 const result=await make().availableCoaches({upcoming:true,localDate:'2026-10-01'} as any);
 expect(result.localDate).toBe('2026-10-01');expect(result.items).toEqual([]);
});
it('preserves Coach and branch filters while searching upcoming dates',async()=>{
 expect((await make().availableCoaches({upcoming:true,coachName:'Fixture',branchId:'branch-1'} as any)).items[0].coachId).toBe('coach-1');
 expect((await make().availableCoaches({upcoming:true,branchId:'branch-2'} as any)).items).toEqual([]);
});

it('bounds upcoming slot reads and reports the dates actually reached when a large directory truncates search',async()=>{
 const tools=make();let reads=0;
 vi.spyOn(tools,'execute').mockImplementation(async name=>name==='list_coaches'?{items:Array.from({length:100},(_,index)=>({coachId:`coach-${index}`,name:`Coach ${index}`}))}:(reads++,{items:[]}));
 const result=await tools.availableCoaches({upcoming:true});
 expect(reads).toBe(140);expect(result).toMatchObject({items:[],searchedFromLocalDate:'2026-10-01',searchedThroughLocalDate:'2026-10-02',truncated:true});
});
it('stops scheduling reads after the deadline and never claims to have checked all seven dates',async()=>{
 const tools=make();let wall=1000,reads=0;
 const time=vi.spyOn(Date,'now').mockImplementation(()=>wall);
 vi.spyOn(tools,'execute').mockImplementation(async name=>{
  if(name==='list_coaches')return {items:[{coachId:'coach-1',name:'Fixture Coach'}]};
  reads++;wall+=35001;return {items:[]};
 });
 try{const result=await tools.availableCoaches({upcoming:true});
 expect(reads).toBe(1);expect(result).toMatchObject({items:[],searchedFromLocalDate:'2026-10-01',searchedThroughLocalDate:'2026-10-01',truncated:true});}
 finally{time.mockRestore();}
});

it('searches an explicit next-week range using canonical slots and preserves a unique server Coach context',async()=>{
 const tools=make();const result=await tools.availableCoaches({upcoming:true,searchFromLocalDate:'2026-10-02',coachId:'coach-1'});
 expect(result.items[0]).toMatchObject({coachId:'coach-1',startAtMillis:start});expect(result.localDate).toBe('2026-10-02');expect(tools.context).toMatchObject({coachId:'coach-1',localDate:'2026-10-02',durationMinutes:60});
});

it('does not turn the requesting Member missing paid capability into zero eligible Coaches',async()=>{
 store.documents.delete('orgs/org-1/membershipAccounts/member-1');
 const list=vi.fn(async()=>['coach-1']);const tools=new AssistantBookingTools(store,auth,'org-1',list,eligibleCoach,()=>now);
 await expect(tools.execute('list_coaches',{})).rejects.toMatchObject({code:'permission-denied',message:'An active Basic or Premium membership is required for this action.'});
 expect(list).not.toHaveBeenCalled();
});
it('does not turn an expired Member entitlement into zero bookable Coaches',async()=>{
 store.documents.get('orgs/org-1/membershipAccounts/member-1')!.expiresAtMillis=now-1;
 store.documents.get('orgs/org-1/transactions/paid')!.expiresAtMillis=now-1;
 await expect(make().availableCoaches({upcoming:true})).rejects.toMatchObject({code:'permission-denied',message:'An active Basic or Premium membership is required for this action.'});
});
it('propagates a published Coach quote configuration failure rather than silently deleting that Coach',async()=>{
 store.documents.get('orgs/org-1/coaches/coach-1')!.consultationFeeMinor=null;
 await expect(make().execute('list_coaches',{})).rejects.toMatchObject({code:'failed-precondition',message:'The Coach needs a valid published consultation fee.'});
});

it.each(['xendit','billplz'])('accepts cleared %s membership receipts for Coach discovery with canonical paid verification',async provider=>{
 store.documents.get('orgs/org-1/transactions/paid')!.provider=provider;
 expect(await make().execute('list_coaches',{})).toMatchObject({items:[{coachId:'coach-1',name:'Fixture Coach'}]});
});
it.each(['completed_refund','wrong_owner','pending','expiry_mismatch'])('keeps Coach access closed for %s membership evidence',async mode=>{
 const receipt=store.documents.get('orgs/org-1/transactions/paid')!;receipt.provider='xendit';
 if(mode==='completed_refund')receipt.refundStatus='completed';if(mode==='wrong_owner')receipt.memberId='other';if(mode==='pending')receipt.paymentStatus='pending';if(mode==='expiry_mismatch')receipt.expiresAtMillis=now+1;
 await expect(make().execute('list_coaches',{})).rejects.toMatchObject({code:'permission-denied',unverified:true});
});
