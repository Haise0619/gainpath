import { readAll } from '../../platform/firestore/store';
import { prefetchReads } from '../../platform/firestore/prefetch-reads';
import type { DocumentData, DocumentStore, TransactionPort } from '../../platform/firestore/store';
import { requireVerifiedEmail } from '../../platform/auth-context';
import { DomainError } from '../../platform/errors';
import { InputValidationError, requiredIdentifier } from '../../platform/validation';
import { allowed, dateEpoch, dateGrid, integer, localDate, object, plusDate, SLOT } from './coach-availability-contracts';
import { storedBooking, type BookingResolution } from './booking-record';
import { currentBookingMembership, currentBookingPolicy, requireBookingOrganization } from './booking-validation';
import {selectedPaymentProjection,type SelectedPaymentMetadata} from '../commerce/booking-payment-selection';
export interface BookingCursor { startAtMillis: number; bookingId: string }
export interface BookingQuery { organizationId: string; ownerField: 'memberId' | 'coachId' | 'branchId'; ownerId: string; branchIds?: readonly string[]; firstStartAtMillis: number; throughStartAtMillis: number; cursor?: BookingCursor; newestFirst?: boolean; limit: 21 }
export interface BookingQueryReader { read(query: BookingQuery): Promise<{ path: string; data: DocumentData }[]> }
export interface PersistedBookingRecord extends Partial<SelectedPaymentMetadata> {
  schemaVersion: 1; bookingId: string; organizationId: string; memberId: string; coachId: string; branchId: string; requestId: string;
  startAtMillis: number; endAtMillis: number; durationMinutes: 30 | 60; status: 'pending_hold' | 'confirmed' | 'cancelled' | 'expired' | 'completed' | 'refunded';
  holdExpiresAtMillis: number; localDate: string; timeZone: string; policyVersion: string; createdAtMillis: number;
  resolvedAtMillis?: number; resolution?: BookingResolution;
  startLabel: string; endLabel: string; expiryLabel: string;
  memberDisplayName?: string;
  cancellationReason?: string;
  cancelledBy?: string;
  feeMinor?: number;
  reviewStars?: number;
  paymentStatus?: 'pending' | 'cleared';
  refundStatus?: 'approved' | 'rejected' | 'processing' | 'uncertain' | 'completed' | 'failed';
  refundReviewRequired?: boolean;
  refundUnavailable?: boolean;
}
export interface BookingPage { schemaVersion: 1; serverNowMillis: number; timeZone: string; firstLocalDate: string; throughLocalDate: string; records: PersistedBookingRecord[]; nextCursor?: BookingCursor; omittedInvalidRecords?: number }
const review = () => new DomainError('failed-precondition', 'Stored bookings need authorized review.');
function after(a: BookingCursor, b: BookingCursor) { return a.startAtMillis > b.startAtMillis || (a.startAtMillis === b.startAtMillis && a.bookingId > b.bookingId); }
export function projectBooking(row: { path: string; data: DocumentData }, q: Pick<BookingQuery, 'organizationId' | 'ownerField' | 'ownerId' | 'branchIds' | 'firstStartAtMillis' | 'throughStartAtMillis'>, includeCancellationDetails = false, includeMemberChangeDetails = false): PersistedBookingRecord {
  try {
    const d = storedBooking(row.data, q.organizationId, String(row.data.bookingId));
    if (row.path !== `orgs/${q.organizationId}/bookings/${d.bookingId}` || d[q.ownerField] !== q.ownerId
      || (q.branchIds && !q.branchIds.includes(d.branchId)) || d.startAtMillis < q.firstStartAtMillis || d.startAtMillis >= q.throughStartAtMillis) throw review();
    const formatter = new Intl.DateTimeFormat('en-GB', { timeZone: d.timeZone, hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZoneName: 'shortOffset' });
    const { createdBy: _private, ...publicData } = d;
    if (d.status === 'refunded' || (d.status === 'cancelled' && ((d.resolution === 'coach_cancelled' && !includeCancellationDetails)
      || (d.resolution === 'member_confirmed_cancelled' && !includeMemberChangeDetails)))) {
      delete (publicData as any).resolution;
      delete (publicData as any).resolvedAtMillis;
      delete (publicData as any).cancellationReason;
      delete (publicData as any).cancelledBy;
    }
    return { ...publicData, startLabel: formatter.format(Number(d.startAtMillis)), endLabel: formatter.format(Number(d.endAtMillis)),
      expiryLabel: `${localDate(Number(d.holdExpiresAtMillis), d.timeZone)} ${formatter.format(Number(d.holdExpiresAtMillis))}` } as unknown as PersistedBookingRecord;
  } catch { throw review(); }
}
export async function getBookingListService(store: DocumentStore, auth: { uid: string; token: Record<string, unknown> } | undefined, raw: unknown, reader: BookingQueryReader, clock = Date.now): Promise<BookingPage> {
  requireVerifiedEmail(auth);
  const input = object(raw); allowed(input, ['schemaVersion', 'organizationId', 'coachId', 'branchId', 'firstLocalDate', 'dayCount', 'cursor', 'includeParticipantNames', 'includeCancellationDetails', 'includeReviewDetails', 'includeMemberChangeDetails', 'includePaymentDetails','includeSelectedPaymentMethod','allowPartialResults', 'coachHistory']);
  if (input.coachHistory !== undefined && typeof input.coachHistory !== 'boolean') throw new InputValidationError('Invalid coach history flag.');
  const coachHistory = input.coachHistory === true;
  if (input.allowPartialResults !== undefined && typeof input.allowPartialResults !== "boolean") throw new InputValidationError("Invalid partial results flag.");
  if(input.includeSelectedPaymentMethod!==undefined&&typeof input.includeSelectedPaymentMethod!=='boolean')throw new InputValidationError('Invalid payment method projection.');
  if (input.includePaymentDetails !== undefined && typeof input.includePaymentDetails !== 'boolean') throw new InputValidationError('includePaymentDetails must be a boolean.');
  if (input.includeMemberChangeDetails !== undefined && typeof input.includeMemberChangeDetails !== 'boolean') throw new InputValidationError('includeMemberChangeDetails must be a boolean.');
  if (input.includeReviewDetails !== undefined && typeof input.includeReviewDetails !== 'boolean') throw new InputValidationError('includeReviewDetails must be a boolean.');
  if (input.includeParticipantNames !== undefined && typeof input.includeParticipantNames !== 'boolean') throw new InputValidationError('includeParticipantNames must be a boolean.');
  if (input.includeCancellationDetails !== undefined && typeof input.includeCancellationDetails !== 'boolean') throw new InputValidationError('includeCancellationDetails must be a boolean.');
  if (input.schemaVersion !== 1) throw new InputValidationError('schemaVersion 1 is required.');
  const org = requiredIdentifier(input.organizationId, 'organizationId'), uid = requiredIdentifier(auth!.uid, 'actorId');
  const selectedCoach = input.coachId === undefined ? undefined : requiredIdentifier(input.coachId, 'coachId');
  const selectedBranch = input.branchId === undefined ? undefined : requiredIdentifier(input.branchId, 'branchId');
  if (selectedCoach && selectedBranch) throw new InputValidationError('Choose a Coach or branch scope.');
  if (input.firstLocalDate !== undefined) dateEpoch(input.firstLocalDate);
  const dayCount = input.dayCount === undefined ? 31 : integer(input.dayCount, 1, 31);
  let cursor: BookingCursor | undefined;
  if (input.cursor !== undefined) {
    if (coachHistory && input.firstLocalDate === undefined) throw new InputValidationError('Coach history pagination requires the original first date.');
    const c = object(input.cursor); allowed(c, ['startAtMillis', 'bookingId']);
    cursor = { startAtMillis: integer(c.startAtMillis, 1), bookingId: requiredIdentifier(c.bookingId, 'bookingId') };
    if (cursor.startAtMillis % SLOT) throw new InputValidationError('Cursor must use the UTC time grid.');
  }
  const serverNowMillis = integer(clock(), 1);
  const scope = async (tx: TransactionPort) => {
    const facts = await prefetchReads(tx, [
      `users/${uid}`, `orgs/${org}/members/${uid}`, `orgs/${org}`, `orgs/${org}/settings/booking`,
    ]);
    const actor = await currentBookingMembership(facts, org, uid);
    await requireBookingOrganization(facts, org);
    const policy = currentBookingPolicy(await facts.get(`orgs/${org}/settings/booking`));
    let ownerField: BookingQuery['ownerField'], ownerId: string, activeBranches: string[] | undefined;
    if (selectedBranch !== undefined) {
      if (actor.role !== 'admin' || !await tx.get(`orgs/${org}/branches/${selectedBranch}`)) {
        throw new DomainError('permission-denied', 'Admin branch scope is unavailable.');
      }
      ownerField = 'branchId'; ownerId = selectedBranch;
    }
    else if (actor.role === 'member') { ownerField = 'memberId'; ownerId = uid; if (selectedCoach !== undefined) throw new DomainError('permission-denied', 'Member scope uses the authenticated owner.'); }
    else if (actor.role === 'coach') {
      ownerField = 'coachId'; ownerId = uid;
      if (selectedCoach !== undefined && selectedCoach !== uid) throw new DomainError('permission-denied', 'Coach scope uses the authenticated owner.');
      const branches = await readAll(tx, actor.branchIds.map(b => `orgs/${org}/branches/${b}`));
      activeBranches = actor.branchIds.filter((_b, i) => branches[i]?.status === 'active');
    } else if (actor.role === 'admin' && selectedCoach !== undefined) { ownerField = 'coachId'; ownerId = selectedCoach; }
    else throw new DomainError('permission-denied', 'A supported booking owner or selected Admin Coach is required.');
    return { role: actor.role, assignments: actor.branchIds, policy, ownerField, ownerId, activeBranches };
  };
  const before = await store.transact(scope), today = localDate(serverNowMillis, before.policy.timeZone), horizon = plusDate(today, 30);
  if (coachHistory && before.role !== 'coach') throw new DomainError('permission-denied', 'Coach history requires the authenticated Coach.');
  const lastAllowed = coachHistory ? today : horizon;
  const firstLocalDate = input.firstLocalDate as string | undefined ??
    (coachHistory ? plusDate(today, 1 - dayCount) : today);
  if (firstLocalDate < plusDate(today, -90) || firstLocalDate > lastAllowed) {
    throw new InputValidationError(coachHistory
      ? 'Choose the past 90 days through today.'
      : 'Choose the past 90 days through 30 days ahead.');
  }
  const throughLocalDate = [plusDate(firstLocalDate, dayCount - 1), lastAllowed].sort()[0];
  const firstStartAtMillis = dateGrid(firstLocalDate, before.policy.timeZone).slots[0], lastGrid = dateGrid(throughLocalDate, before.policy.timeZone);
  const throughStartAtMillis = lastGrid.slots.at(-1)! + SLOT;
  if (cursor && (cursor.startAtMillis < firstStartAtMillis || cursor.startAtMillis >= throughStartAtMillis)) throw new InputValidationError('Cursor is outside the requested range.');
  const q: BookingQuery = { organizationId: org, ownerField: before.ownerField, ownerId: before.ownerId, ...(before.activeBranches === undefined ? {} : { branchIds: before.activeBranches }), firstStartAtMillis, throughStartAtMillis, ...(cursor ? { cursor } : {}), ...(coachHistory ? { newestFirst: true } : {}), limit: 21 };
  const rows = before.activeBranches?.length === 0 ? [] : await reader.read(q);
  const current = await store.transact(scope);
  if (JSON.stringify(before) !== JSON.stringify(current)) throw new DomainError('permission-denied', 'Booking access changed. Refresh the current account scope.');
  if (!Array.isArray(rows) || rows.length > 21) throw review();
  const includeCancellationDetails = input.includeCancellationDetails === true;
  const allowPartial = input.allowPartialResults === true && before.role === 'member';
  const ids = new Set<string>();
  const records: PersistedBookingRecord[] = [];
  let previous = cursor, last: BookingCursor | undefined;
  let omittedInvalidRecords = 0;
  for (const [index, row] of rows.entries()) {
    const { bookingId, startAtMillis } = row.data;
    if (typeof bookingId !== 'string' || typeof startAtMillis !== 'number' ||
        !Number.isSafeInteger(startAtMillis) || startAtMillis % SLOT ||
        row.path !== `orgs/${org}/bookings/${bookingId}` ||
        row.data.organizationId !== org || row.data[q.ownerField] !== q.ownerId ||
        startAtMillis < q.firstStartAtMillis || startAtMillis >= q.throughStartAtMillis ||
        (q.branchIds && !q.branchIds.includes(String(row.data.branchId)))) throw review();
    const key = { startAtMillis, bookingId: requiredIdentifier(bookingId, 'bookingId') };
    if (ids.has(bookingId) || (previous && !(coachHistory ? after(previous, key) : after(key, previous)))) throw review();
    ids.add(bookingId);
    previous = key;
    if (index < 20) last = key;
    try {
      const record = projectBooking(row, q, includeCancellationDetails, input.includeMemberChangeDetails === true);
      if (index < 20) records.push(record);
    } catch (error) {
      if (!allowPartial || !(error instanceof DomainError) || error.code !== 'failed-precondition') throw error;
      if (index < 20) omittedInvalidRecords++;
    }
  }
  // Related names and transaction fees; private contact/account fields never enter the projection.
  await store.transact(async tx => {
    if (JSON.stringify(before) !== JSON.stringify(await scope(tx))) throw new DomainError('permission-denied', 'Booking access changed. Refresh the current account scope.');
    const memberIds = input.includeParticipantNames === true ? [...new Set(records.map(r => r.memberId))] : [];
    const paths = [...memberIds.map(id => `orgs/${org}/members/${id}`),
      ...records.map(r => `orgs/${org}/transactions/${r.bookingId}`),
      ...(input.includeReviewDetails === true ? records.map(r => `orgs/${org}/bookings/${r.bookingId}/review/current`) : [])];
    const values = await readAll(tx, paths);
    const members = new Map(memberIds.map((id, i) => [id, values[i]]));
    records.forEach((record, i) => {
      const member = members.get(record.memberId);
      const name = member?.organizationId === org ? member.displayName : undefined;
      if (typeof name === 'string' && name.trim() && name.trim().length <= 120) record.memberDisplayName = name.trim();
      const payment = values[memberIds.length + i];
      if (input.allowPartialResults !== undefined && typeof input.allowPartialResults !== "boolean") throw new InputValidationError("Invalid partial results flag.");
  if(input.includeSelectedPaymentMethod===true&&payment?.schemaVersion===1&&payment.environment==='sandbox'&&['billplz','xendit'].includes(String(payment.provider))&&payment.organizationId===org&&payment.bookingId===record.bookingId&&payment.memberId===record.memberId&&payment.coachId===record.coachId&&payment.branchId===record.branchId)Object.assign(record,selectedPaymentProjection(payment));
      if (payment && Number.isSafeInteger(payment.amountMinor) && Number(payment.amountMinor) >= 0) record.feeMinor = Number(payment.amountMinor);
      if (input.includePaymentDetails === true && payment?.schemaVersion === 1
          && payment.organizationId === org && payment.bookingId === record.bookingId
          && payment.memberId === record.memberId && payment.coachId === record.coachId && payment.branchId === record.branchId
          && ['pending', 'cleared'].includes(String(payment.paymentStatus))) {
        record.paymentStatus = payment.paymentStatus as 'pending' | 'cleared';
        if (payment.paymentStatus === 'cleared') {
          if (allowPartial && payment.provider === 'xendit' &&
              payment.refundStatus === 'failed' && payment.refundFailureCode === 'REFUND_NOT_SUPPORTED')
            record.refundUnavailable = true;
          if (payment.fulfilmentStatus === 'reconciliation_required' && payment.refundReviewRequired === true) record.refundReviewRequired = true;
          if (['approved', 'rejected', 'processing', 'uncertain', 'completed', 'failed'].includes(String(payment.refundStatus)))
            record.refundStatus = payment.refundStatus as PersistedBookingRecord['refundStatus'];
        }
      }
      const saved = input.includeReviewDetails === true ? values[memberIds.length + records.length + i] : undefined;
      if (saved?.schemaVersion === 1 && saved.bookingId === record.bookingId && saved.coachId === record.coachId && saved.memberId === record.memberId
          && Number.isInteger(saved.stars) && Number(saved.stars) >= 1 && Number(saved.stars) <= 5) record.reviewStars = Number(saved.stars);
    });
  });
  return { schemaVersion: 1, serverNowMillis, timeZone: before.policy.timeZone, firstLocalDate, throughLocalDate, records,
    ...(rows.length > 20 && last ? { nextCursor: last } : {}),
    ...(omittedInvalidRecords ? { omittedInvalidRecords } : {}) };
}
