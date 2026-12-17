import { authorizeAdminReport } from '../analytics/admin-reporting';
import { DomainError } from '../../platform/errors';
import { requiredIdentifier } from '../../platform/validation';
import type { DocumentStore, DocumentData } from '../../platform/firestore/store';

type Actor = Parameters<typeof authorizeAdminReport>[1];
export interface AdminReviewReader {
  aggregate(org: string, coach: string): Promise<{count: number; total: number}>;
  latest(org: string, coach: string): Promise<{id: string; data: DocumentData}[]>;
}
export async function adminCoachReviews(store: DocumentStore, actor: Actor | undefined,
  input: Record<string, unknown>, reader: AdminReviewReader) {
  if (!actor) throw new DomainError('unauthenticated', 'Sign in to view reviews.');
  const org = requiredIdentifier(input.organizationId, 'organizationId');
  const coach = requiredIdentifier(input.coachId, 'coachId');
  const root = `orgs/${org}`;
  const check = () => store.transact(async tx => {
    await authorizeAdminReport(tx, actor, org);
    const profile = await tx.get(`${root}/coachProfiles/${coach}`);
    const publication = await tx.get(`${root}/coaches/${coach}`);
    if (!profile && !publication) throw new DomainError('not-found', 'Coach profile not found.');
  });
  await check();
  const [totals, rows] = await Promise.all([reader.aggregate(org, coach), reader.latest(org, coach)]);
  const fail = () => new DomainError('failed-precondition', 'Stored reviews need authorized review.');
  if (!Number.isSafeInteger(totals.count) || totals.count < 0 || !Number.isSafeInteger(totals.total)
    || totals.total < totals.count || totals.total > totals.count * 5 || rows.length > 10 || rows.length > totals.count) throw fail();
  const reviews = await store.transact(async tx => {
    await authorizeAdminReport(tx, actor, org);
    const seen = new Set<string>();
    const result: {stars:number; text:string; reviewedAtMillis:number; authorLabel:string}[] = [];
    for (const {id, data: r} of rows) {
      if (r.schemaVersion !== 1 || r.bookingId !== id || r.coachId !== coach || seen.has(id)
        || typeof r.memberId !== 'string' || !Number.isInteger(r.stars) || Number(r.stars) < 1 || Number(r.stars) > 5
        || !Number.isSafeInteger(r.reviewedAtMillis) || Number(r.reviewedAtMillis) <= 0 || Number(r.reviewedAtMillis) > Date.now()
        || (r.reviewText !== undefined && (typeof r.reviewText !== 'string' || r.reviewText.length > 500))) throw fail();
      requiredIdentifier(id, 'bookingId'); seen.add(id);
      const booking = await tx.get(`${root}/bookings/${id}`);
      const note = await tx.get(`${root}/bookings/${id}/consultation/current`);
      if (booking?.bookingId !== id || booking.coachId !== coach || booking.memberId !== r.memberId
        || !['completed','refunded'].includes(String(booking.status)) || note?.bookingId !== id
        || note.coachId !== coach || note.memberId !== r.memberId) throw fail();
      result.push({stars:Number(r.stars),text:typeof r.reviewText === 'string' ? r.reviewText : '',
        reviewedAtMillis:Number(r.reviewedAtMillis),authorLabel:'Verified member'});
    }
    return result;
  });
  await check();
  return {coachId:coach, reviewCount:totals.count,
    averageRating:totals.count ? totals.total / totals.count : null, reviews};
}
