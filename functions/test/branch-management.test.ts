import { expect, it } from 'vitest';
import { branchManagement, type BranchList } from '../src/modules/identity/branch-management';
import { MemoryStore } from './memory-store';

const list: BranchList = async (_org, activeOnly) => [
  { id: 'main', data: { displayName: 'Main', status: 'active' } },
  ...(!activeOnly ? [{ id: 'old', data: { displayName: 'Old', status: 'inactive' } }] : []),
];
const actor = (uid: string) => ({ uid, token: { email_verified: true } });
const request = (action: string, data: object = {}) => ({ organizationId: 'gym', action, ...data });

function fixture() {
  const store = new MemoryStore();
  store.documents.set('orgs/gym', { status: 'active' });
  for (const role of ['member', 'admin']) {
    store.documents.set(`users/${role}`, { organizationId: 'gym', primaryBranchId: 'main' });
    store.documents.set(`orgs/gym/members/${role}`, { organizationId: 'gym', role, status: 'active', branchIds: ['main'] });
  }
  store.documents.set('orgs/gym/branches/main', { status: 'active', displayName: 'Main', legacyField: true });
  store.documents.set('orgs/gym/branches/other', { status: 'active', displayName: 'Other' });
  return store;
}

it('updates Coach membership and publication together using the expected assignment', async () => {
  const store = fixture();
  store.documents.set('users/coach', {organizationId: 'gym'});
  store.documents.set('orgs/gym/members/coach', {organizationId: 'gym',
    role: 'coach', status: 'active', branchIds: ['main']});
  store.documents.set('orgs/gym/coaches/coach', {status: 'published',
    revision: 2, branchIds: ['main'], displayName: 'Fixture Coach'});
  const change = request('saveCoachAssignments', {
    coachId: 'coach', expectedBranchIds: ['main'], branchIds: ['other', 'main'],
  });
  await expect(branchManagement(store,list,actor('member'),change))
    .rejects.toMatchObject({code: 'permission-denied'});
  await expect(branchManagement(store,list,actor('admin'),change))
    .resolves.toEqual({branchIds: ['main', 'other']});
  expect(store.documents.get('orgs/gym/coaches/coach')).toMatchObject({
    revision: 3, displayName: 'Fixture Coach', branchIds: ['main', 'other'],
  });
  await expect(branchManagement(store,list,actor('admin'),change))
    .rejects.toMatchObject({code: 'aborted'});
});

it('hides inactive branches from members and keeps home preference separate from booking access', async () => {
  const store = fixture();
  expect(await branchManagement(store, list, actor('member'), request('list'))).toMatchObject({
    records: [{ branchId: 'main' }], homeBranchId: 'main',
  });
  expect(await branchManagement(store, list, actor('member'), request('setHome', { branchId: 'other' }))).toEqual({ homeBranchId: 'other' });
  expect(store.documents.get('orgs/gym/members/member')?.branchIds).toEqual(['main']);
  expect(store.documents.get('users/member')?.primaryBranchId).toBe('main');
  expect(await branchManagement(store, list, actor('member'), request('setSelected', { branchId: 'main' }))).toEqual({ selectedBranchId: 'main' });
  expect(await branchManagement(store, list, actor('member'), request('list'))).toMatchObject({
    selectedBranchId: 'main', homeBranchId: 'other',
  });
  store.documents.set('orgs/gym/branches/main', { status: 'inactive' });
  expect(await branchManagement(store, list, actor('member'), request('list'))).not.toHaveProperty('selectedBranchId');
  await expect(branchManagement(store, list, actor('member'), request('save', {
    branchId: 'main', branch: { displayName: 'Changed', status: 'active' },
  }))).rejects.toMatchObject({ code: 'permission-denied' });
});

it('validates coordinates and preserves existing branch fields on an Admin edit', async () => {
  const store = fixture();
  const save = (branch: object) => branchManagement(store, list, actor('admin'), request('save', { branchId: 'main', branch }));
  await expect(save({ displayName: 'Main', status: 'active', latitude: 91, longitude: 101 }))
    .rejects.toMatchObject({ code: 'invalid-argument' });
  await expect(save({ displayName: 'Main', status: 'active', latitude: 3.12, longitude: 101.65,
    openingHours: Array(7).fill({ open: '09:00', close: '20:00' }),
  })).resolves.toMatchObject({ branch: { latitude: 3.12, timeZone: 'Asia/Kuala_Lumpur' } });
  expect(store.documents.get('orgs/gym/branches/main')?.legacyField).toBe(true);
});

it('returns the booking owner’s historical location even after a branch change', async () => {
  const store = fixture();
  store.documents.set('orgs/gym/branches/old', {
    status: 'inactive', displayName: 'Old', address: 'Recorded address',
  });
  store.documents.set('orgs/gym/bookings/owned', { memberId: 'member', branchId: 'old' });
  store.documents.set('orgs/gym/bookings/private', { memberId: 'someone-else', branchId: 'old' });
  const lookup = (bookingId: string) =>
    branchManagement(store, list, actor('member'), request('bookingLocation', { bookingId }));
  await expect(lookup('owned')).resolves.toEqual({
    branch: { branchId: 'old', displayName: 'Old', address: 'Recorded address' },
  });
  await expect(lookup('private')).rejects.toMatchObject({ code: 'permission-denied' });
});

it('validates newly submitted optional branch contacts and normalizes international phone separators',async()=>{
 const store=fixture();const save=(branch:object)=>branchManagement(store,list,actor('admin'),request('save',{branchId:'main',branch:{displayName:'Main',status:'active',...branch}}));
 for(const contactEmail of ['kirito','a@@b.com','a b@example.com','a@example'])await expect(save({contactEmail})).rejects.toMatchObject({code:'invalid-argument'});
 for(const contactPhone of ['abc','+60','0123456789','++60123456789','+601234abc'])await expect(save({contactPhone})).rejects.toMatchObject({code:'invalid-argument'});
 await expect(save({contactEmail:' info@example.com ',contactPhone:'+60 (12) 345-6789'})).resolves.toMatchObject({branch:{contactEmail:'info@example.com',contactPhone:'+60123456789'}});
 await expect(save({contactEmail:'',contactPhone:''})).resolves.toMatchObject({branch:{contactEmail:'',contactPhone:''}});
});
it('validates a changed Malaysian postcode using existing or submitted country while keeping optional blanks',async()=>{
 const store=fixture();const save=(branch:object)=>branchManagement(store,list,actor('admin'),request('save',{branchId:'main',branch:{displayName:'Main',status:'active',...branch}}));
 for(const postalCode of ['1234','123456','12A45'])await expect(save({country:'Malaysia',postalCode})).rejects.toMatchObject({code:'invalid-argument'});
 await expect(save({country:'Malaysia',postalCode:'50450'})).resolves.toMatchObject({branch:{postalCode:'50450'}});
 await expect(save({postalCode:'bad'})).rejects.toMatchObject({code:'invalid-argument'});
 await expect(save({postalCode:''})).resolves.toMatchObject({branch:{postalCode:''}});
 await expect(save({country:'United Kingdom',postalCode:'SW1A 1AA'})).resolves.toMatchObject({branch:{postalCode:'SW1A 1AA'}});
});
it('preserves untouched legacy branch contacts and partial address on unrelated edits',async()=>{
 const store=fixture();Object.assign(store.documents.get('orgs/gym/branches/main')!,{contactEmail:'old internal email',contactPhone:'03-1234 5678',country:'Malaysia',postalCode:'old postcode',city:'',state:'',address:''});
 const save=(branch:object)=>branchManagement(store,list,actor('admin'),request('save',{branchId:'main',branch:{displayName:'Updated',status:'active',...branch}}));
 await expect(save({})).resolves.toMatchObject({branch:{contactEmail:'old internal email',contactPhone:'03-1234 5678',postalCode:'old postcode'}});
 await expect(save({contactEmail:'old internal email',contactPhone:'03-1234 5678',country:'Malaysia',postalCode:'old postcode',city:'',state:'',address:''})).resolves.toMatchObject({branch:{displayName:'Updated',contactPhone:'03-1234 5678',postalCode:'old postcode'}});
});

it('rejects earlier or equal closing times and preserves stored data', async () => {
  const store = fixture();
  const before = structuredClone(store.documents.get('orgs/gym/branches/main'));
  const save = (openingHours: object[]) => branchManagement(store, list, actor('admin'), request('save', {
    branchId: 'main', branch: {displayName: 'Main', status: 'active', openingHours},
  }));
  for (const close of ['08:00', '09:00']) {
    await expect(save(Array(7).fill({open: '09:00', close}))).rejects.toMatchObject({code: 'invalid-argument'});
    expect(store.documents.get('orgs/gym/branches/main')).toEqual(before);
  }
  const valid = [{open: '09:00', close: '17:00'}, {allDay: true}, ...Array(5).fill({closed: true})];
  await expect(save(valid)).resolves.toMatchObject({branch: {openingHours: valid}});
});
