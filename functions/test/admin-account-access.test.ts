import { expect, it, vi } from 'vitest';
import { adminAccountAccess } from '../src/modules/identity/admin-account-access';
import { MemoryStore } from './memory-store';

const auth = { uid: 'admin', token: { email_verified: true } };
const root = 'orgs/gym';
const memberPath = `${root}/members/target`;
const bookingPath = `${root}/bookings/upcoming`;
const request = { schemaVersion: 1, organizationId: 'gym', targetId: 'target', targetRole: 'coach' };
const operation = { reason: 'Requested by the gym manager', requestId: 'one', expectedRevision: 0 };

function fixture(role = 'admin', targetRole = 'coach') {
  const store = new MemoryStore();
  store.documents.set(root, { status: 'active' });
  store.documents.set('users/admin', { organizationId: 'gym', role });
  store.documents.set(`${root}/members/admin`, { organizationId: 'gym', role, status: 'active', branchIds: [] });
  store.documents.set('users/target', { organizationId: 'gym', role: targetRole });
  store.documents.set(memberPath, { organizationId: 'gym', role: targetRole, status: 'active', branchIds: ['main'] });
  let disabled = false;
  const identity = {
    read: vi.fn(async () => ({ disabled })),
    setDisabled: vi.fn(async (_id, value: boolean) => { disabled = value; }),
    revoke: vi.fn(async () => {}),
  };
  let now = 1000;
  const run = (action: string, fields = {}) => adminAccountAccess(store, auth, { ...request, targetRole, action, ...fields }, identity, () => now);
  return { store, run, identity, advance: () => { now += 180000; } };
}

it('previews current obligations and suspends a coach without cancelling or changing existing records', async () => {
  const { store, run, identity } = fixture();
  const booking = { coachId: 'target', status: 'confirmed', endAtMillis: 5000 };
  store.documents.set(bookingPath, booking);
  store.documents.set(`${root}/transactions/payment`, { coachId: 'target', fulfilmentStatus: 'reconciliation_required' });
  store.documents.set(`${root}/coaches/target`, { status: 'published', revision: 2 });
  expect(await run('accountAccessOverview')).toMatchObject({ status: 'active', openBookings: 1, upcomingBookings: 1, paymentsToReview: 1 });
  expect(await run('updateAccountAccess', { ...operation, enabled: false })).toMatchObject({ status: 'suspended', revision: 2, pendingAccess: null });
  expect(identity.setDisabled).toHaveBeenCalledWith('target', true);
  expect(identity.revoke).toHaveBeenCalledWith('target');
  expect(await run('updateAccountAccess', { ...operation, enabled: false })).toMatchObject({ status: 'suspended', revision: 2 });
  expect(identity.revoke).toHaveBeenCalledTimes(1);
  expect(store.documents.get(bookingPath)).toEqual(booking);
  expect(store.documents.get(`${root}/coaches/target`)).toMatchObject({ status: 'inactive', revision: 3 });
  expect(await run('updateAccountAccess', { ...operation, requestId: 'two', expectedRevision: 2, enabled: true })).toMatchObject({ status: 'active', revision: 4 });
  expect(store.documents.get(`${root}/coaches/target`)?.status).toBe('inactive');
});

it('leaves an externally disabled identity outside the managed restore flow', async () => {
  const { store, run, identity } = fixture();
  identity.read.mockResolvedValue({ disabled: true });
  await expect(run('updateAccountAccess', { ...operation, enabled: false })).rejects.toMatchObject({ code: 'failed-precondition' });
  expect(store.documents.get(memberPath)?.status).toBe('active');
  expect(identity.revoke).not.toHaveBeenCalled();
});

it('blocks stale writes and unauthorized roles before any auth mutation', async () => {
  const staff = fixture('staff');
  await expect(staff.run('updateAccountAccess', { ...operation, enabled: false })).rejects.toMatchObject({ code: 'permission-denied' });
  expect(staff.identity.setDisabled).not.toHaveBeenCalled();
  const admin = fixture();
  await expect(admin.run('updateAccountAccess', { ...operation, expectedRevision: 8, enabled: false })).rejects.toMatchObject({ code: 'aborted' });
  expect(admin.identity.setDisabled).not.toHaveBeenCalled();
});

it('keeps membership suspended when auth fails and allows a safe retry', async () => {
  const { store, run, identity } = fixture('admin', 'member');
  identity.revoke.mockRejectedValueOnce(new Error('temporary failure'));
  await expect(run('updateAccountAccess', { ...operation, enabled: false })).rejects.toMatchObject({ code: 'unavailable' });
  expect(store.documents.get(memberPath)?.status).toBe('suspended');
  expect(await run('accountAccessOverview')).toMatchObject({ revision: 1, pendingAccess: 'suspend' });
  expect(await run('updateAccountAccess', { ...operation, requestId: 'retry', expectedRevision: 1, enabled: false })).toMatchObject({ status: 'suspended', revision: 3 });
});

it('queues deletion for review, blocks approval with obligations, and preserves approved records', async () => {
  const { store, run, identity } = fixture('admin', 'member');
  await run('updateAccountAccess', { ...operation, enabled: false });
  expect(await run('requestAccountDeletion', { ...operation, requestId: 'request', expectedRevision: 2 })).toMatchObject({ deletionStatus: 'requested', revision: 3 });
  store.documents.set(bookingPath, { memberId: 'target', status: 'confirmed' });
  const review = { ...operation, requestId: 'review', expectedRevision: 3, decision: 'approve' };
  await expect(run('reviewAccountDeletion', review)).rejects.toMatchObject({ code: 'failed-precondition', message: expect.stringContaining('1 open booking') });
  store.documents.set(bookingPath, { memberId: 'target', status: 'completed' });
  expect(await run('reviewAccountDeletion', review)).toMatchObject({ deletionStatus: 'approved', revision: 4 });
  expect(store.documents.has('users/target')).toBe(true);
  expect(store.documents.has(bookingPath)).toBe(true);
  expect(identity.setDisabled).toHaveBeenCalledTimes(1);
});
