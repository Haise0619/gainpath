import { requireVerifiedEmail } from '../../platform/auth-context';
import { DomainError } from '../../platform/errors';
import { readAll, type DocumentData, type DocumentStore, type TransactionPort } from '../../platform/firestore/store';
import { InputValidationError, requiredIdentifier } from '../../platform/validation';
import { projectBooking, type BookingCursor, type BookingQuery, type BookingQueryReader } from './booking-list-service';
import { bookingReview, storedBooking, type StoredBooking } from './booking-record';
import { validBookingId, validBookingTime } from './booking-validation';
import { allowed, dateGrid, integer, localDate, MAX_TIME, object, SLOT } from './coach-availability-contracts';
import {
  coachEarningSession, coachPerformance, coachPerformanceScope, coachingPaymentAmount, EARNING_STATES,
  sessionCommission, sessionPaymentMatches, sessionReviewStars,
} from './coach-performance-service';

const MALAYSIA_TIME_ZONE = 'Asia/Kuala_Lumpur';
const PAGE_SIZE = 20;
const MAX_HISTORY_SCAN_PAGES = 5;
const COMMON_FIELDS = ['schemaVersion', 'organizationId', 'action'];
const REFUND_STATUSES = ['approved', 'rejected', 'processing', 'uncertain', 'completed', 'failed'] as const;

type Auth = Parameters<typeof coachPerformance>[1];
type Session = ReturnType<typeof coachEarningSession>;
type BookingRecord = ReturnType<typeof projectBooking>;
type ReviewDocument = { id: string; data: DocumentData };
interface Readers {
  bookings: BookingQueryReader;
  reviews: (organizationId: string, coachId: string) => Promise<ReviewDocument[]>;
}

interface HistoryPage {
  schemaVersion: 1;
  coachId: string;
  todayLocalDate: string;
  records: Session[];
  nextCursor?: BookingCursor;
}

interface Detail {
  schemaVersion: 1;
  coachId: string;
  session: Session;
  booking: BookingRecord;
  paymentStatus?: BookingRecord['paymentStatus'];
  refundStatus?: BookingRecord['refundStatus'];
  collectedMinor?: number;
}

interface ReviewRecord {
  bookingId: string;
  memberName: string;
  stars: number;
  reviewedAtMillis: number;
  sessionStartAtMillis: number;
  comment?: string;
}

async function earningsAccess(store: DocumentStore, org: string, uid: string) {
  const scope = (tx: TransactionPort) => coachPerformanceScope(tx, org, uid);
  const before = await store.transact(scope);
  const check = async (tx: TransactionPort) => {
    if (JSON.stringify(await scope(tx)) !== JSON.stringify(before)) {
      throw new DomainError('permission-denied', 'Coach access changed. Reload earnings.');
    }
  };
  const permits = (booking: StoredBooking) => booking.coachId === uid && before.active.includes(booking.branchId);
  return { org, uid, active: before.active, check, permits };
}
type Access = Awaited<ReturnType<typeof earningsAccess>>;

function memberName(org: string, member?: DocumentData) {
  const name = member?.organizationId === org && typeof member.displayName === 'string' ? member.displayName.trim() : '';
  return name && name.length <= 120 ? name : 'Member';
}

function sessionPaths(booking: StoredBooking) {
  const { organizationId: org, bookingId: id } = booking;
  const root = `orgs/${org}/bookings/${id}`;
  return [
    `orgs/${org}/transactions/${id}`, `${root}/consultation/current`, `${root}/review/current`,
    `orgs/${org}/coachEarnings/${id}`, `orgs/${org}/members/${booking.memberId}`,
  ] as const;
}

function sessionSnapshot(booking: StoredBooking, [savedPayment, note, review, existing, member]: (DocumentData | undefined)[]) {
  // Older booking payments have the booking/member binding without a coach or branch snapshot.
  const payment = sessionPaymentMatches(booking, savedPayment) ? savedPayment : undefined;
  const name = memberName(booking.organizationId, member);
  const stars = (booking.status === 'completed' || booking.status === 'refunded') && review?.bookingId === booking.bookingId
    ? sessionReviewStars(booking, review) : null;
  const amounts = sessionCommission(booking, payment, note, existing);
  return { session: coachEarningSession(booking, name, payment, amounts, existing, stars), payment, name };
}

function historyQuery(input: DocumentData, access: Access): BookingQuery {
  const startOfDate = (date: unknown) => dateGrid(date as string, MALAYSIA_TIME_ZONE).slots[0];
  const endOfDate = (date: unknown) => dateGrid(date as string, MALAYSIA_TIME_ZONE).slots.at(-1)! + SLOT;
  const firstStartAtMillis = input.firstLocalDate === undefined ? 1 : startOfDate(input.firstLocalDate);
  const throughStartAtMillis = input.throughLocalDate === undefined ? MAX_TIME + 1 : endOfDate(input.throughLocalDate);
  if (throughStartAtMillis <= firstStartAtMillis) throw new InputValidationError('Choose an end date on or after the start date.');
  if (input.newestFirst !== undefined && typeof input.newestFirst !== 'boolean') throw new InputValidationError('Invalid session sort order.');
  let cursor: BookingCursor | undefined;
  if (input.cursor !== undefined) {
    const value = object(input.cursor);
    allowed(value, ['startAtMillis', 'bookingId']);
    cursor = { startAtMillis: integer(value.startAtMillis, 1), bookingId: requiredIdentifier(value.bookingId, 'bookingId') };
    if (cursor.startAtMillis % SLOT || cursor.startAtMillis < firstStartAtMillis || cursor.startAtMillis >= throughStartAtMillis) {
      throw new InputValidationError('Session cursor is outside the requested range.');
    }
  }
  return { organizationId: access.org, ownerField: 'coachId', ownerId: access.uid, branchIds: access.active,
    firstStartAtMillis, throughStartAtMillis, newestFirst: input.newestFirst !== false, ...(cursor ? { cursor } : {}), limit: 21 };
}

function keyOrder(a: BookingCursor, b: BookingCursor) {
  return a.startAtMillis - b.startAtMillis || (a.bookingId < b.bookingId ? -1 : a.bookingId > b.bookingId ? 1 : 0);
}

async function history(store: DocumentStore, access: Access, input: DocumentData, reader: BookingQueryReader, now: number): Promise<HistoryPage> {
  allowed(input, [...COMMON_FIELDS, 'firstLocalDate', 'throughLocalDate', 'state', 'memberId', 'cursor', 'newestFirst']);
  const base = historyQuery(input, access);
  const state = input.state;
  if (state !== undefined && !EARNING_STATES.some(value => value === state)) throw new InputValidationError('Invalid earnings state.');
  const memberId = input.memberId === undefined ? undefined : requiredIdentifier(input.memberId, 'memberId');
  const records: Session[] = [];
  const result = { schemaVersion: 1 as const, coachId: access.uid, todayLocalDate: localDate(now, MALAYSIA_TIME_ZONE), records };
  if (!access.active.length) return result;
  let cursor = base.cursor;
  for (let batch = 0; batch < MAX_HISTORY_SCAN_PAGES; batch++) {
    const rows = await reader.read({ ...base, cursor });
    if (!Array.isArray(rows) || rows.length > base.limit) throw bookingReview();
    let last = cursor;
    const rawBookings = rows.map(({ path, data }) => {
      if (!validBookingId(data.bookingId) || path !== `orgs/${access.org}/bookings/${data.bookingId}`) throw bookingReview();
      const booking = storedBooking(data, access.org, data.bookingId);
      if (!access.permits(booking) || booking.startAtMillis < base.firstStartAtMillis || booking.startAtMillis >= base.throughStartAtMillis
        || (last && keyOrder(booking, last) * (base.newestFirst ? -1 : 1) <= 0)) throw bookingReview();
      last = booking;
      return booking;
    });
    const snapshots = await store.transact(async tx => {
      await access.check(tx);
      const candidates = rawBookings.slice(0, PAGE_SIZE);
      const bookingPaths = candidates.map(booking => `orgs/${access.org}/bookings/${booking.bookingId}`);
      const canonical = await readAll(tx, bookingPaths);
      const currentBookings = candidates.map((sampled, i) => {
        const current = storedBooking(canonical[i], access.org, sampled.bookingId);
        if (!access.permits(current) || current.branchId !== sampled.branchId || current.memberId !== sampled.memberId
          || current.startAtMillis !== sampled.startAtMillis) throw new DomainError('permission-denied', 'Booking access changed.');
        return current;
      });
      const paths = currentBookings.map(booking => memberId === undefined || booking.memberId === memberId ? sessionPaths(booking) : []);
      const values = await readAll(tx, paths.flat());
      let index = 0;
      return currentBookings.map((booking, i) => {
        const count = paths[i].length;
        if (!count) return undefined;
        const { session } = sessionSnapshot(booking, values.slice(index, index + count));
        index += count;
        return session;
      });
    });
    for (const [i, session] of snapshots.entries()) {
      if (session && (state === undefined || state === session.earningState)) {
        if (records.length === PAGE_SIZE) return { ...result, nextCursor: cursor };
        records.push(session);
      }
      const { bookingId, startAtMillis } = rawBookings[i];
      cursor = { bookingId, startAtMillis };
    }
    if (rows.length <= PAGE_SIZE) return result;
  }
  // At the scan limit, resume from the final inspected key even if filters hid every row.
  return { ...result, nextCursor: cursor };
}

async function detail(store: DocumentStore, access: Access, input: DocumentData): Promise<Detail> {
  allowed(input, [...COMMON_FIELDS, 'bookingId']);
  const id = requiredIdentifier(input.bookingId, 'bookingId');
  return store.transact(async tx => {
    await access.check(tx);
    const path = `orgs/${access.org}/bookings/${id}`;
    const current = storedBooking(await tx.get(path), access.org, id);
    if (!access.permits(current)) throw new DomainError('permission-denied', 'Booking access is private to the assigned Coach.');
    const { session, payment, name } = sessionSnapshot(current, await readAll(tx, sessionPaths(current)));
    const booking = projectBooking({ path, data: current }, { organizationId: access.org, ownerField: 'coachId',
      ownerId: access.uid, branchIds: access.active, firstStartAtMillis: 1, throughStartAtMillis: MAX_TIME + 1 }, true, true);
    if (name !== 'Member') booking.memberDisplayName = name;
    if (session.stars !== null) booking.reviewStars = session.stars;
    const feeMinor = coachingPaymentAmount(payment);
    if (feeMinor !== null) booking.feeMinor = feeMinor;
    const paymentStatus = feeMinor !== null && (payment?.paymentStatus === 'pending' || payment?.paymentStatus === 'cleared')
      ? payment.paymentStatus : undefined;
    const refundStatus = paymentStatus === 'cleared' ? REFUND_STATUSES.find(status => status === payment?.refundStatus) : undefined;
    if (paymentStatus) booking.paymentStatus = paymentStatus;
    if (refundStatus) booking.refundStatus = refundStatus;
    if (paymentStatus === 'cleared' && payment?.refundReviewRequired === true) booking.refundReviewRequired = true;
    return { schemaVersion: 1, coachId: access.uid, session, booking,
      ...(paymentStatus ? { paymentStatus } : {}), ...(refundStatus ? { refundStatus } : {}),
      ...(paymentStatus === 'cleared' && feeMinor !== null ? { collectedMinor: feeMinor } : {}) };
  });
}

function verifyReview(row: ReviewDocument, booking: StoredBooking | undefined, note: DocumentData | undefined,
  canonical: DocumentData | undefined, member: DocumentData | undefined, access: Access, now: number): ReviewRecord | undefined {
  const r = row.data;
  if (!booking || !access.permits(booking) || (booking.status !== 'completed' && booking.status !== 'refunded')
    || !note || note.schemaVersion !== 1 || note.bookingId !== row.id || note.coachId !== booking.coachId || note.memberId !== booking.memberId
    || (note.organizationId !== undefined && note.organizationId !== access.org)
    || !canonical || r.memberId !== booking.memberId || (r.organizationId !== undefined && r.organizationId !== access.org)
    || (canonical.organizationId !== undefined && canonical.organizationId !== access.org)) return;
  const mirroredFields = ['schemaVersion', 'bookingId', 'coachId', 'memberId', 'stars', 'reviewedAtMillis'];
  if (mirroredFields.some(field => r[field] !== canonical[field]) || (r.reviewText ?? '') !== (canonical.reviewText ?? '')) return;
  const stars = sessionReviewStars(booking, r);
  if (stars === null || !validBookingTime(r.reviewedAtMillis) || r.reviewedAtMillis > now
    || (r.reviewText !== undefined && (typeof r.reviewText !== 'string' || r.reviewText.length > 500))) return;
  const comment = typeof r.reviewText === 'string' ? r.reviewText.trim() : '';
  return { bookingId: row.id, stars, memberName: memberName(access.org, member), reviewedAtMillis: r.reviewedAtMillis,
    sessionStartAtMillis: booking.startAtMillis, ...(comment ? { comment } : {}) };
}

async function reviews(store: DocumentStore, access: Access, input: DocumentData, reader: Readers['reviews'], now: number) {
  allowed(input, COMMON_FIELDS);
  const mirrored = access.active.length ? await reader(access.org, access.uid) : [];
  if (mirrored.length > 2000) throw new DomainError('resource-exhausted', 'Review history exceeds the supported report size.');
  const candidates = mirrored.filter(({ id, data }) => validBookingId(id) && data.bookingId === id && data.coachId === access.uid
    && data.schemaVersion === 1 && validBookingId(data.memberId));
  const byBooking = new Map<string, ReviewRecord>();
  for (let offset = 0; offset < candidates.length; offset += PAGE_SIZE) {
    const batch = candidates.slice(offset, offset + PAGE_SIZE);
    const verified = await store.transact(async tx => {
      await access.check(tx);
      const paths = batch.flatMap(({ id, data }) => {
        const path = `orgs/${access.org}/bookings/${id}`;
        return [path, `${path}/consultation/current`, `${path}/review/current`, `orgs/${access.org}/members/${data.memberId}`];
      });
      const values = await readAll(tx, paths);
      return batch.map((row, i) => {
        const [raw, note, canonical, member] = values.slice(i * 4, i * 4 + 4);
        if (!raw || raw.coachId !== access.uid || !access.active.includes(String(raw.branchId))) return;
        try {
          return verifyReview(row, storedBooking(raw, access.org, row.id), note, canonical, member, access, now);
        } catch (error) {
          if (error instanceof DomainError && error.code === 'failed-precondition') return;
          throw error;
        }
      });
    });
    for (const review of verified) if (review) byBooking.set(review.bookingId, review);
  }
  const records = [...byBooking.values()].sort((a, b) => b.reviewedAtMillis - a.reviewedAtMillis || a.bookingId.localeCompare(b.bookingId));
  const distribution = [0, 0, 0, 0, 0];
  let total = 0;
  for (const review of records) {
    distribution[5 - review.stars]++;
    total += review.stars;
  }
  const reviewCount = records.length;
  return { schemaVersion: 1 as const, coachId: access.uid, records, distribution, reviewCount,
    averageRating: reviewCount ? total / reviewCount : null };
}

export function getCoachPerformance(store: DocumentStore, auth: Auth, raw: { action: 'history' } & DocumentData,
  readers: Readers, clock?: () => number): Promise<HistoryPage>;
export function getCoachPerformance(store: DocumentStore, auth: Auth, raw: { action: 'detail' } & DocumentData,
  readers: Readers, clock?: () => number): Promise<Detail>;
export function getCoachPerformance(store: DocumentStore, auth: Auth, raw: { action: 'reviews' } & DocumentData,
  readers: Readers, clock?: () => number): ReturnType<typeof reviews>;
export function getCoachPerformance(store: DocumentStore, auth: Auth, raw: unknown, readers: Readers, clock?: () => number):
  Promise<HistoryPage | Detail | Awaited<ReturnType<typeof reviews>> | Awaited<ReturnType<typeof coachPerformance>>>;
export async function getCoachPerformance(store: DocumentStore, auth: Auth, raw: unknown, readers: Readers, clock = Date.now) {
  requireVerifiedEmail(auth);
  const input = object(raw);
  if (input.action === undefined) return coachPerformance(store, auth, input, readers.bookings, clock);
  if (input.schemaVersion !== 1) throw new InputValidationError('schemaVersion 1 is required.');
  if (input.action !== 'history' && input.action !== 'detail' && input.action !== 'reviews') throw new InputValidationError('Unsupported coach earnings action.');
  const org = requiredIdentifier(input.organizationId, 'organizationId'), uid = requiredIdentifier(auth!.uid, 'actorId');
  const scope = await earningsAccess(store, org, uid);
  const now = clock();
  const result = input.action === 'history' ? await history(store, scope, input, readers.bookings, now)
    : input.action === 'detail' ? await detail(store, scope, input) : await reviews(store, scope, input, readers.reviews, now);
  await store.transact(scope.check);
  return result;
}
