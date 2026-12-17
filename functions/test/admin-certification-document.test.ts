import {it,expect,vi} from 'vitest';
import {adminCertificationDocument} from '../src/modules/coaching/admin-certification-document';
import {MemoryStore} from './memory-store';
const id='0123456789abcdef0123456789abcdef',actor={uid:'admin',token:{email_verified:true}};
const input={organizationId:'gym',coachId:'coach',certificationId:id,expectedRevision:2};
function fixture(role='admin') {
 const store=new MemoryStore();store.documents.set('orgs/gym',{status:'active'});
 store.documents.set('users/admin',{organizationId:'gym',role});
 store.documents.set('orgs/gym/members/admin',{organizationId:'gym',role,status:'active',branchIds:[]});
 store.documents.set(`orgs/gym/coachProfiles/coach/certifications/${id}`,{id,coachId:'coach',revision:2,status:'archived',storagePath:`orgs/gym/coachCertifications/coach/${id}`,upload:{generation:'123'}});return store;
}
const download=async()=>({bytes:Buffer.from('%PDF-1.4 fixture'),contentType:'application/pdf'});
it('admin previews archived private documents using the stored generation',async()=>{
 const read=vi.fn(download);const result=await adminCertificationDocument(fixture(),actor,input,read);
 expect(Buffer.from(result.bytesBase64,'base64').toString()).toBe('%PDF-1.4 fixture');
 expect(read).toHaveBeenCalledWith(`orgs/gym/coachCertifications/coach/${id}`,'123');
});
it('denies member, anonymous and cross-org reads before Storage access',async()=>{
 const read=vi.fn(download);
 await expect(adminCertificationDocument(fixture('member'),actor,input,read)).rejects.toMatchObject({code:'permission-denied'});
 await expect(adminCertificationDocument(fixture(),undefined,input,read)).rejects.toMatchObject({code:'unauthenticated'});
 await expect(adminCertificationDocument(fixture(),actor,{...input,organizationId:'other'},read)).rejects.toMatchObject({code:'permission-denied'});
 expect(read).not.toHaveBeenCalled();
});
it('rejects stale revisions, cross-coach paths and authorization drift',async()=>{
 await expect(adminCertificationDocument(fixture(),actor,{...input,expectedRevision:1},download)).rejects.toMatchObject({code:'aborted'});
 const store=fixture();await expect(adminCertificationDocument(store,actor,input,async()=>{store.documents.get('orgs/gym/members/admin')!.status='suspended';return download();})).rejects.toMatchObject({code:'permission-denied'});
 const bad=fixture();bad.documents.get(`orgs/gym/coachProfiles/coach/certifications/${id}`)!.storagePath='other';
 await expect(adminCertificationDocument(bad,actor,input,download)).rejects.toMatchObject({code:'failed-precondition'});
});
it('preserves missing-file errors and rejects oversized or invalid content',async()=>{
 await expect(adminCertificationDocument(fixture(),actor,input,async()=>{throw {code:404};})).rejects.toMatchObject({code:'not-found'});
 for(const bytes of [Buffer.alloc(0),Buffer.from('wrong'),Buffer.alloc(5*1024*1024+1)]) {
  await expect(adminCertificationDocument(fixture(),actor,input,async()=>({bytes,contentType:'application/pdf'}))).rejects.toMatchObject({code:'failed-precondition'});
 }
});
