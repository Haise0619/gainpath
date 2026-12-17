import { describe, expect, it } from 'vitest';
import { groupClasses, type ClassStore, type ClassTransaction } from '../src/modules/group-classes/group-classes';
import type { DocumentData } from '../src/platform/firestore/store';
const root = 'orgs/org', now = 10000000;
function fixture() {
  const row = { coachId: 'coach', title: 'Yoga', category: 'Yoga', branchId: 'branch', venue: 'Room', startAtMillis: now + 1000, endAtMillis: now + 2000, capacity: 12, activeCount: 3, openAtMillis: now - 1000, closeAtMillis: now + 500, state: 'Published', privateNotes: 'secret', participants: ['member'], totalRegistrations: 100 };
  const docs: Record<string, DocumentData> = { 'users/coach': { organizationId: 'org' }, [root]: { status: 'active' }, [root + '/members/coach']: { organizationId: 'org', status: 'active', role: 'coach', branchIds: [] }, [root + '/branches/branch']: { displayName: 'Main Studio', status: 'inactive' } };
  for (const [id, data] of Object.entries({ own: row, past: { ...row, startAtMillis: now - 2000, endAtMillis: now - 1000 }, cancelled: { ...row, state: 'Cancelled' }, draft: { ...row, state: 'Draft' }, other: { ...row, coachId: 'other' } })) docs[root + '/groupClasses/' + id] = data;
  const reads: string[] = []; let writes = 0; const filters: unknown[] = [];
  const tx: ClassTransaction = { get: async path => { reads.push(path); return docs[path]; }, list: async (path: string, filter?: { field: string; value: unknown }) => { filters.push(filter); return Object.entries(docs).filter(([key]) => key.startsWith(path + '/') && !key.slice(path.length + 1).includes('/')).map(([key, data]) => ({ id: key.slice(path.length + 1), data })); }, create: () => { writes++; }, set: () => { writes++; }, remove: () => { writes++; } };
  const store: ClassStore = { transact: work => work(tx) };
  const call = (extra: DocumentData = {}, verified = true) => groupClasses(store, { uid: 'coach', token: { email_verified: verified } }, { schemaVersion: 1, organizationId: 'org', action: 'coachList', ...extra }, () => now);
  return { docs, call, reads, filters, writes: () => writes };
}
describe('assigned coach group class reads', () => {
  it('returns only own non-draft history with safe fields and no writes', async () => {
    const f = fixture(), result = await f.call();
    expect(result).toMatchObject({ serverNowMillis: now, classes: [{ id: 'own', branchName: 'Main Studio', status: 'Open' }, { id: 'past', status: 'Completed' }, { id: 'cancelled', status: 'Cancelled' }] });
    const rows = (result as { classes: DocumentData[] }).classes;
    expect(rows).toHaveLength(3);
    expect(Object.keys(rows[0]).sort()).toEqual(['id', 'title', 'category', 'branchId', 'branchName', 'venue', 'startAtMillis', 'endAtMillis', 'capacity', 'activeCount', 'status'].sort());
    expect(f.filters).toEqual([{ field: 'coachId', value: 'coach' }]);
    expect(f.reads.some(path => path.includes('/participants') || path === root + '/branches')).toBe(false);
    expect(f.writes()).toBe(0);
  });
  it('rejects impersonation', async () => { const f = fixture(); await expect(f.call({ coachId: 'other' })).rejects.toMatchObject({ code: 'permission-denied' }); expect(f.writes()).toBe(0); });
  it.each(['member', 'admin', 'staff'])('denies coachList to %s', async role => { const f = fixture(); f.docs[root + '/members/coach'].role = role; await expect(f.call()).rejects.toMatchObject({ code: 'permission-denied' }); expect(f.writes()).toBe(0); });
  it.each(['list', 'join', 'save', 'options', 'cancel'])('preserves denial of coach %s action', async action => { const f = fixture(); await expect(f.call({ action, id: 'own' })).rejects.toMatchObject({ code: 'permission-denied' }); expect(f.writes()).toBe(0); });
  it('allows assigned coach to read non-draft detail and participants', async () => {
    const f = fixture();
    f.docs[root + '/groupClasses/own/participants/m1'] = { status: 'Registered', name: 'Alice', registeredAtMillis: now - 500 };
    const result = await f.call({ action: 'detail', id: 'own' }) as { item: DocumentData; participants: DocumentData[] };
    expect(result.item.id).toBe('own');
    expect(result.participants).toEqual([expect.objectContaining({ memberId: 'm1', name: 'Alice', status: 'Registered' })]);
    await expect(f.call({ action: 'detail', id: 'other' })).rejects.toMatchObject({ code: 'permission-denied' });
    await expect(f.call({ action: 'detail', id: 'draft' })).rejects.toMatchObject({ code: 'permission-denied' });
    expect(f.writes()).toBe(0);
  });
  it('allows assigned coach to mark attendance after class ends and denies non-owner', async () => {
    const f = fixture();
    const created: Record<string, DocumentData> = {};
    const sets: Record<string, DocumentData> = {};
    const tx: ClassTransaction = {
      get: async path => f.docs[path],
      list: async path => Object.entries(f.docs).filter(([key]) => key.startsWith(path + '/') && !key.slice(path.length + 1).includes('/')).map(([key, data]) => ({ id: key.slice(path.length + 1), data })),
      create: (path, data) => { created[path] = data; },
      set: (path, data) => { sets[path] = data; f.docs[path] = data; },
      remove: () => {},
    };
    const store: ClassStore = { transact: work => work(tx) };
    const call = (extra: DocumentData) => groupClasses(store, { uid: 'coach', token: { email_verified: true } }, { schemaVersion: 1, organizationId: 'org', requestId: 'req-1', ...extra }, () => now);
    f.docs[root + '/groupClasses/past/participants/m1'] = { status: 'Registered', name: 'Alice' };
    f.docs[root + '/groupClasses/own/participants/m1'] = { status: 'Registered', name: 'Alice' };
    await expect(call({ action: 'attendance', id: 'own', memberId: 'm1', status: 'Attended' })).rejects.toMatchObject({ code: 'failed-precondition' });
    await expect(call({ action: 'attendance', id: 'other', memberId: 'm1', status: 'Attended' })).rejects.toMatchObject({ code: 'permission-denied' });
    const res = await call({ action: 'attendance', id: 'past', memberId: 'm1', status: 'Attended' });
    expect(res).toMatchObject({ saved: true, id: 'past' });
    expect(sets[root + '/groupClasses/past/participants/m1']).toMatchObject({ status: 'Attended', markedBy: 'coach' });
    expect(sets[root + '/groupClasses/past']).toMatchObject({ attendedCount: 1, absentCount: 0 });
    expect(Object.keys(created).some(p => p.includes('/groupClassCommands/'))).toBe(true);
  });
  it('writes coach notifications on admin publish, schedule/coach update, and cancel', async () => {
    const f = fixture();
    const created: Record<string, DocumentData> = {};
    const tx: ClassTransaction = {
      get: async path => f.docs[path],
      list: async path => Object.entries(f.docs).filter(([key]) => key.startsWith(path + '/') && !key.slice(path.length + 1).includes('/')).map(([key, data]) => ({ id: key.slice(path.length + 1), data })),
      create: (path, data) => { created[path] = data; f.docs[path] = data; },
      set: (path, data) => { f.docs[path] = data; },
      remove: () => {},
    };
    const store: ClassStore = { transact: work => work(tx) };
    f.docs[root + '/members/admin'] = { organizationId: 'org', status: 'active', role: 'admin', branchIds: [] };
    f.docs['users/admin'] = { organizationId: 'org' };
    f.docs[root + '/branches/branch'].status = 'active';
    f.docs[root + '/coaches/coach'] = { status: 'published', displayName: 'Coach A', branchIds: ['branch'] };
    f.docs[root + '/coaches/other'] = { status: 'published', displayName: 'Coach B', branchIds: ['branch'] };
    f.docs[root + '/settings/booking'] = {
      schemaVersion: 1, policyVersion: 'v1', timeZone: 'Asia/Kuala_Lumpur',
      maxActiveBookingsPerMemberPerDay: 4, holdMinutes: 15,
    };
    const slotStart = Math.ceil((now + 3600000) / 1800000) * 1800000;
    const slotEnd = slotStart + 3600000;
    f.docs[root + '/groupClasses/draft'] = {
      ...f.docs[root + '/groupClasses/draft'],
      startAtMillis: slotStart, endAtMillis: slotEnd, openAtMillis: now - 1000, closeAtMillis: slotStart - 1000,
    };
    const weekday = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'][new Date(slotStart + 8 * 3600000).getUTCDay()];
    const dayKey = new Date(slotStart + 8 * 3600000).toISOString().slice(0, 10);
    for (const c of ['coach', 'other']) {
      f.docs['users/' + c] = { organizationId: 'org' };
      f.docs[root + '/members/' + c] = { organizationId: 'org', status: 'active', role: 'coach', branchIds: ['branch'] };
      f.docs[root + '/coachProfiles/' + c] = { branchIds: ['branch'] };
      f.docs[root + '/coachAvailability/' + c + '/days/' + dayKey] = {
        schemaVersion: 1, timeZone: 'Asia/Kuala_Lumpur', policyVersion: 'v1', revision: 1,
        createdAtMillis: now, updatedAtMillis: now,
        windows: [{ branchId: 'branch', startAtMillis: slotStart, endAtMillis: slotEnd }],
      };
    }
    const adminCall = (requestId: string, extra: DocumentData) =>
      groupClasses(store, { uid: 'admin', token: { email_verified: true } }, { schemaVersion: 1, organizationId: 'org', requestId, ...extra }, () => now);
    await adminCall('r-pub', { action: 'publish', id: 'draft' });
    expect(Object.values(created)).toContainEqual(expect.objectContaining({ type: 'group_class', recipientId: 'coach', title: 'Group class assigned', groupClassId: 'draft' }));
    await adminCall('r-upd', {
      action: 'save', id: 'draft', confirmChanges: true,
      item: {
        title: 'Yoga', description: 'Relax', venue: 'Room 2', branchId: 'branch', coachId: 'other',
        category: 'Yoga', eligibility: 'Paid Members', difficulty: 'All levels',
        startAtMillis: slotStart, endAtMillis: slotEnd, openAtMillis: now - 1000, closeAtMillis: slotStart - 1000, capacity: 12,
      },
    });
    expect(Object.values(created)).toContainEqual(expect.objectContaining({ type: 'group_class', recipientId: 'coach', title: 'Group class unassigned', groupClassId: 'draft' }));
    expect(Object.values(created)).toContainEqual(expect.objectContaining({ type: 'group_class', recipientId: 'other', title: 'Group class assigned', groupClassId: 'draft' }));
    await adminCall('r-can', { action: 'cancel', id: 'draft', confirmChanges: true });
    expect(Object.values(created)).toContainEqual(expect.objectContaining({ type: 'group_class', recipientId: 'other', title: 'Group class cancelled', groupClassId: 'draft' }));
  });
  it.each(['inactive', 'cross-org', 'inactive-org', 'unverified'])('preserves %s guard', async failure => { const f = fixture(); if (failure === 'inactive') f.docs[root + '/members/coach'].status = 'inactive'; if (failure === 'cross-org') f.docs['users/coach'].organizationId = 'other'; if (failure === 'inactive-org') f.docs[root].status = 'inactive'; await expect(f.call({}, failure !== 'unverified')).rejects.toMatchObject({ code: failure === 'inactive-org' ? 'failed-precondition' : 'permission-denied' }); expect(f.writes()).toBe(0); });
});
