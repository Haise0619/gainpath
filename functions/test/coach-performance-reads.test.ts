import { describe, expect, it } from 'vitest';
import type { DocumentData } from '../src/platform/firestore/store';
import type { BookingQueryReader } from '../src/modules/coaching/booking-list-service';
import { getCoachPerformance } from '../src/modules/coaching/coach-performance-reads';
import { MemoryStore } from './memory-store';
import { bookingContextSeeds, now, start } from './booking-fixture';

const root = 'orgs/org-1';
const auth = { uid: 'coach-1', token: { email_verified: true } };
const request = { schemaVersion: 1, organizationId: 'org-1' };
const later = () => Date.parse('2026-12-01T00:00:00Z');

function fixture() {
  const store = new MemoryStore();
  for (const [path, data] of Object.entries(bookingContextSeeds)) store.documents.set(path, structuredClone(data));
  store.documents.set(root + '/members/member-1', { ...bookingContextSeeds['orgs/org-1/members/member-1'], displayName: 'Alex Member', email: 'private@example.test' });
  function booking(id: string, changes: DocumentData = {}, paymentChanges: DocumentData = {}) {
    const path = root + '/bookings/' + id;
    const data = {
      schemaVersion: 1, organizationId: 'org-1', bookingId: id, coachId: 'coach-1', branchId: 'branch-1',
      memberId: 'member-1', createdBy: 'member-1', requestId: 'req-' + id, createdAtMillis: now,
      holdExpiresAtMillis: now + 900000, startAtMillis: start, endAtMillis: start + 3600000,
      durationMinutes: 60, status: 'completed', localDate: '2026-10-02', timeZone: 'Asia/Kuala_Lumpur',
      policyVersion: 'booking-v1', ...changes,
    };
    store.documents.set(path, data);
    store.documents.set(path + '/consultation/current', {
      schemaVersion: 1, organizationId: 'org-1', bookingId: id, coachId: data.coachId, memberId: data.memberId, privateNote: 'private',
    });
    store.documents.set(root + '/transactions/' + id, {
      schemaVersion: 1, type: 'CoachingBooking', organizationId: 'org-1', bookingId: id, coachId: data.coachId,
      branchId: data.branchId, memberId: data.memberId, environment: 'sandbox', provider: 'billplz',
      currency: 'MYR', paymentStatus: 'cleared', fulfilmentStatus: 'confirmed', amountMinor: 10001,
      ...paymentChanges,
    });
  }
  function review(id: string, stars: number, changes: DocumentData = {}) {
    const data = {
      schemaVersion: 1, bookingId: id, coachId: 'coach-1', memberId: 'member-1', stars, reviewText: 'Thanks',
      reviewedAtMillis: start + 7200000, ...changes,
    };
    store.documents.set(root + '/bookings/' + id + '/review/current', data);
    return { id, data };
  }
  const bookings: BookingQueryReader = {
    read: async q => {
      const order = q.newestFirst ? -1 : 1;
      const compare = (a: { startAtMillis: number; bookingId: string }, b: typeof a) =>
        order * (a.startAtMillis - b.startAtMillis || (a.bookingId < b.bookingId ? -1 : a.bookingId > b.bookingId ? 1 : 0));
      return [...store.documents.entries()]
        .filter(([path]) => path.startsWith(root + '/bookings/') && path.split('/').length === 4)
        .filter(([, data]) => data[q.ownerField] === q.ownerId && q.branchIds?.includes(String(data.branchId)))
        .map(([path, data]) => ({ path, data, key: { startAtMillis: Number(data.startAtMillis), bookingId: String(data.bookingId) } }))
        .filter(({ key }) => key.startAtMillis >= q.firstStartAtMillis && key.startAtMillis < q.throughStartAtMillis
          && (!q.cursor || compare(key, q.cursor) > 0))
        .sort((a, b) => compare(a.key, b.key)).slice(0, q.limit);
    },
  };
  const readers = { bookings, reviews: async (_org: string, _coach: string) => [] as ReturnType<typeof review>[] };
  return { store, booking, review, readers };
}

describe('Coach earnings reads', () => {
  it('pages through all-time history with a stable key for sessions at the same time', async () => {
    const { store, booking, readers } = fixture();
    for (let index = 1; index <= 22; index++) booking('b' + String(index).padStart(2, '0'));
    const first = await getCoachPerformance(store, auth, { ...request, action: 'history' }, readers, later);
    expect(first.records).toHaveLength(20);
    expect(first.records[0]).toMatchObject({
      bookingId: 'b22', memberName: 'Alex Member', memberId: 'member-1', serviceName: '1-on-1 Consultation',
      sessionAmountMinor: 10001, coachMinor: 8001, earningState: 'confirmed',
    });
    expect(first.todayLocalDate).toBe('2026-12-01');
    expect(first.nextCursor).toEqual({ startAtMillis: start, bookingId: 'b03' });
    const second = await getCoachPerformance(store, auth, { ...request, action: 'history', cursor: first.nextCursor }, readers, later);
    expect(second.records.map(row => row.bookingId)).toEqual(['b02', 'b01']);
    expect(second.nextCursor).toBeUndefined();
    const ascending = await getCoachPerformance(store, auth, { ...request, action: 'history', newestFirst: false }, readers, later);
    expect(ascending.records[0].bookingId).toBe('b01');
    expect([...store.documents.keys()].some(key => key.includes('/coachEarnings/'))).toBe(false);
  });

  it('keeps scanning past a page of records filtered by earnings state and member', async () => {
    const { store, booking, readers } = fixture();
    for (let i = 0; i < 24; i++) booking('z' + String(i).padStart(2, '0'));
    booking('pending', { status: 'pending_hold' }, { paymentStatus: 'pending' });
    booking('other', { status: 'pending_hold', memberId: 'member-2' }, { paymentStatus: 'pending' });
    const history = await getCoachPerformance(store, auth, {
      ...request, action: 'history', firstLocalDate: '2026-10-02', throughLocalDate: '2026-10-02',
      state: 'pending_payment', memberId: 'member-1',
    }, readers, later);
    expect(history.records.map(row => row.bookingId)).toEqual(['pending']);
    expect(history.nextCursor).toBeUndefined();
  });

  it('returns a continuation after a bounded scan even when every current row is filtered out', async () => {
    const { store, booking, readers } = fixture();
    for (let i = 0; i < 104; i++) booking('z' + String(i).padStart(3, '0'));
    booking('first', { status: 'pending_hold' }, { paymentStatus: 'pending' });
    const input = { ...request, action: 'history' as const, state: 'pending_payment' };
    const first = await getCoachPerformance(store, auth, input, readers, later);
    expect(first.records).toEqual([]);
    expect(first.nextCursor).toEqual({ startAtMillis: start, bookingId: 'z004' });
    const next = await getCoachPerformance(store, auth, { ...input, cursor: first.nextCursor }, readers, later);
    expect(next.records.map(row => row.bookingId)).toEqual(['first']);
    expect(next.nextCursor).toBeUndefined();
  });

  it('uses Malaysia midnight for filters and the history calendar date', async () => {
    const { store, booking, readers } = fixture();
    const utcDayStart = Date.parse('2026-10-02T16:00:00Z');
    store.documents.set(root + '/settings/booking', { ...bookingContextSeeds['orgs/org-1/settings/booking'], timeZone: 'UTC' });
    booking('before', { startAtMillis: utcDayStart - 3600000, endAtMillis: utcDayStart, timeZone: 'UTC' });
    booking('midnight', { startAtMillis: utcDayStart, endAtMillis: utcDayStart + 3600000, timeZone: 'UTC' });
    const result = await getCoachPerformance(store, auth, { ...request, action: 'history', firstLocalDate: '2026-10-03', throughLocalDate: '2026-10-03' }, readers, () => utcDayStart);
    expect(result.todayLocalDate).toBe('2026-10-03');
    expect(result.records.map(row => row.bookingId)).toEqual(['midnight']);
  });

  it('shows booking, earnings and payment status for the authenticated coach', async () => {
    const { store, booking, readers } = fixture();
    booking('settled', {}, { refundStatus: 'processing' });
    const result = await getCoachPerformance(store, auth, { ...request, action: 'detail', bookingId: 'settled' }, readers, later);
    expect(result).toMatchObject({
      session: { bookingId: 'settled', earningState: 'payment_review', eligible: false, coachMinor: 0, sessionAmountMinor: 10001 },
      booking: { bookingId: 'settled', memberDisplayName: 'Alex Member', startAtMillis: start, durationMinutes: 60 },
      paymentStatus: 'cleared', refundStatus: 'processing', collectedMinor: 10001,
    });
    expect(result.booking).not.toHaveProperty('createdBy');
    expect(result.booking).not.toHaveProperty('privateNote');
    expect(result.booking).not.toHaveProperty('email');
    booking('wrong-branch', { branchId: 'branch-2' });
    await expect(getCoachPerformance(store, auth, { ...request, action: 'detail', bookingId: 'wrong-branch' }, readers, later))
      .rejects.toMatchObject({ code: 'permission-denied' });
    await expect(getCoachPerformance(store, { ...auth, uid: 'member-1' }, { ...request, action: 'history' }, readers, later))
      .rejects.toMatchObject({ code: 'permission-denied' });
  });

  it('omits transaction amounts and status when its coach or branch binding does not match', async () => {
    const { store, booking, readers } = fixture();
    booking('other-coach-payment', {}, { coachId: 'coach-2' });
    booking('other-branch-payment', {}, { branchId: 'branch-2' });
    for (const bookingId of ['other-coach-payment', 'other-branch-payment']) {
      const result = await getCoachPerformance(store, auth, { ...request, action: 'detail', bookingId }, readers, later);
      expect(result.session).toMatchObject({ eligible: false, coachMinor: 0, sessionAmountMinor: null });
      expect(result.paymentStatus).toBeUndefined();
      expect(result.booking.feeMinor).toBeUndefined();
    }
  });

  it('counts only deduplicated canonical reviews from currently permitted bookings, including refunded sessions', async () => {
    const { store, booking, review, readers } = fixture();
    booking('reviewed', { status: 'refunded' });
    booking('outside', { branchId: 'branch-2' });
    booking('mismatch');
    const verified = review('reviewed', 5);
    const outside = review('outside', 3);
    const mismatch = review('mismatch', 2);
    readers.reviews = async () => [verified, verified, outside, { ...mismatch, data: { ...mismatch.data, stars: 4 } }];
    const result = await getCoachPerformance(store, auth, { ...request, action: 'reviews' }, readers, later);
    expect(result).toEqual({
      schemaVersion: 1, coachId: 'coach-1', averageRating: 5, reviewCount: 1, distribution: [1, 0, 0, 0, 0],
      records: [{ bookingId: 'reviewed', memberName: 'Alex Member', stars: 5, reviewedAtMillis: start + 7200000, sessionStartAtMillis: start, comment: 'Thanks' }],
    });
  });

  it('rejects the history when the active branch becomes unavailable during a query', async () => {
    const { store, booking, readers } = fixture();
    booking('b1');
    const read = readers.bookings.read;
    readers.bookings.read = async query => {
      const rows = await read(query);
      store.documents.set(root + '/branches/branch-1', { status: 'disabled' });
      return rows;
    };
    await expect(getCoachPerformance(store, auth, { ...request, action: 'history' }, readers, later))
      .rejects.toMatchObject({ code: 'permission-denied' });
  });
});
