import {it,expect} from 'vitest';
import {adminCoachReviews} from '../src/modules/coaching/admin-coach-reviews';
import {MemoryStore} from './memory-store';
const actor={uid:'admin',token:{email_verified:true}};
const input={organizationId:'gym',coachId:'coach'};
function fixture(role='admin') {
 const store=new MemoryStore();store.documents.set('orgs/gym',{status:'active'});
 store.documents.set('users/admin',{organizationId:'gym',role});
 store.documents.set('orgs/gym/members/admin',{organizationId:'gym',role,status:'active',branchIds:[]});
 store.documents.set('orgs/gym/coachProfiles/coach',{status:'inactive'});
 store.documents.set('orgs/gym/bookings/booking',{bookingId:'booking',coachId:'coach',memberId:'member',status:'completed'});
 store.documents.set('orgs/gym/bookings/booking/consultation/current',{bookingId:'booking',coachId:'coach',memberId:'member'});
 return store;
}
const reader={aggregate:async()=>({count:1,total:4}),latest:async()=>[{id:'booking',data:{schemaVersion:1,bookingId:'booking',coachId:'coach',memberId:'member',stars:4,reviewText:'Helpful coaching',reviewedAtMillis:1000}}]};
it('admin reads verified historical feedback for an inactive coach',async()=>{
 await expect(adminCoachReviews(fixture(),actor,input,reader)).resolves.toMatchObject({reviewCount:1,averageRating:4,reviews:[{text:'Helpful coaching',authorLabel:'Verified member'}]});
});
it('denies members and cross-organization access',async()=>{
 await expect(adminCoachReviews(fixture('member'),actor,input,reader)).rejects.toMatchObject({code:'permission-denied'});
 await expect(adminCoachReviews(fixture(),actor,{...input,organizationId:'other'},reader)).rejects.toMatchObject({code:'permission-denied'});
});
it('rejects orphaned feedback and clears access after role changes',async()=>{
 const store=fixture();store.documents.delete('orgs/gym/bookings/booking');
 await expect(adminCoachReviews(store,actor,input,reader)).rejects.toMatchObject({code:'failed-precondition'});
 const revoked=fixture();
 await expect(adminCoachReviews(revoked,actor,input,{...reader,latest:async()=>{revoked.documents.get('orgs/gym/members/admin')!.status='suspended';return [];}})).rejects.toMatchObject({code:'permission-denied'});
});
