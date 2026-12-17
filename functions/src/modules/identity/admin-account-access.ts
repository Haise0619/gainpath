import { randomUUID } from 'node:crypto';
import { authorizeAdminReport } from '../analytics/admin-reporting';
import { requireVerifiedEmail } from '../../platform/auth-context';
import { DomainError } from '../../platform/errors';
import { readAll, type DocumentData, type DocumentStore, type TransactionPort } from '../../platform/firestore/store';
import { keyOf } from '../../platform/idempotency';
import { InputValidationError, requiredIdentifier } from '../../platform/validation';

type Actor = { uid: string; token: Record<string, unknown> };
export interface AccountAccessIdentity {
  read(uid: string): Promise<{ disabled: boolean }>;
  setDisabled(uid: string, disabled: boolean): Promise<unknown>;
  revoke(uid: string): Promise<unknown>;
}

export const adminAccountActions = new Set(['accountAccessOverview', 'updateAccountAccess', 'requestAccountDeletion', 'reviewAccountDeletion']);
const scanLimit = 500;
// Longer than the callable's 60-second lifetime. Abandoned operations can be resumed in the same direction.
const leaseMillis = 120_000;
const changed = () => new DomainError('aborted', 'This account changed. Refresh before trying again.');
const invalid = () => new InputValidationError('Invalid account action. Add a reason of 5–300 characters and try again.');

async function impact(tx: TransactionPort, root: string, target: string, role: string, now: number) {
  if (!tx.queryDocuments) throw new DomainError('unavailable', 'Account obligations could not be checked. Try again.');
  const search = { field: role === 'coach' ? 'coachId' : 'memberId', value: target, limit: scanLimit + 1 };
  const [bookings, payments] = await Promise.all([
    tx.queryDocuments(`${root}/bookings`, { ...search, select: ['status', 'endAtMillis'] }),
    tx.queryDocuments(`${root}/transactions`, { ...search, select: ['paymentStatus', 'checkoutExpiresAtMillis', 'expiresAtMillis', 'fulfilmentStatus', 'refundReviewRequired', 'refundStatus'] }),
  ]);
  const open = bookings.filter(booking => ['confirmed', 'pending_hold'].includes(String(booking.status)));
  return {
    openBookings: open.length,
    upcomingBookings: open.filter(booking => Number(booking.endAtMillis) > now).length,
    paymentsToReview: payments.filter(payment => payment.fulfilmentStatus === 'reconciliation_required'
      || payment.refundReviewRequired === true
      || ['pending_review', 'pending', 'processing', 'submitted', 'reserved'].includes(String(payment.refundStatus))
      || (payment.paymentStatus === 'pending' && Number(payment.checkoutExpiresAtMillis ?? payment.expiresAtMillis) > now)).length,
    historyLimitReached: bookings.length > scanLimit || payments.length > scanLimit,
  };
}

export async function adminAccountAccess(store: DocumentStore, auth: Actor | undefined, raw: unknown, identity: AccountAccessIdentity, clock = Date.now) {
  requireVerifiedEmail(auth);
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw invalid();
  const data = raw as DocumentData, action = String(data.action), role = String(data.targetRole);
  const overview = action === 'accountAccessOverview', access = action === 'updateAccountAccess';
  const review = action === 'reviewAccountDeletion';
  const fields = ['schemaVersion', 'organizationId', 'targetId', 'targetRole', 'action',
    ...(overview ? [] : ['reason', 'requestId', 'expectedRevision']), ...(access ? ['enabled'] : []), ...(review ? ['decision'] : [])];
  if (data.schemaVersion !== 1 || !adminAccountActions.has(action) || !['member', 'coach'].includes(role)
    || Object.keys(data).length !== fields.length || Object.keys(data).some(key => !fields.includes(key))
    || (access && typeof data.enabled !== 'boolean') || (review && !['approve', 'reject'].includes(String(data.decision)))) throw invalid();
  const org = requiredIdentifier(data.organizationId, 'organizationId'), root = `orgs/${org}`;
  const target = requiredIdentifier(data.targetId, 'targetId'), actor = auth!;
  const reason = typeof data.reason === 'string' ? data.reason.trim() : '';
  if (!overview && (!Number.isSafeInteger(data.expectedRevision) || Number(data.expectedRevision) < 0 || reason.length < 5 || reason.length > 300)) throw invalid();
  if (target === actor.uid) throw new DomainError('permission-denied', 'Admin accounts cannot be managed here.');
  const request = overview ? '' : requiredIdentifier(data.requestId, 'requestId');
  const memberPath = `${root}/members/${target}`, statePath = `${root}/adminAccountActions/${target}`;
  const publicPath = `${root}/coaches/${target}`;
  const receiptPath = `${root}/commandReceipts/${keyOf('adminAccountAccess', actor.uid, request)}`;
  const fingerprint = keyOf(action, target, role, reason, data.enabled ?? null, data.decision ?? null, data.expectedRevision ?? null);
  const pendingDirection = data.enabled === true ? 'restore' : 'suspend';
  const operation = randomUUID();

  async function read(tx: TransactionPort) {
    await authorizeAdminReport(tx, actor, org);
    const [user, member, state = {}] = await readAll(tx, [`users/${target}`, memberPath, statePath]);
    if (user?.organizationId !== org || member?.organizationId !== org || member?.role !== role
      || (user.role !== undefined && user.role !== role) || (member.userId !== undefined && member.userId !== target)
      || user.cohortId !== undefined || member.cohortId !== undefined || user.dataSource === 'fypSimulation' || member.dataSource === 'fypSimulation') {
      throw new DomainError('not-found', `This ${role} account is unavailable in this organization.`);
    }
    return { user, member, state, revision: Number(state.revision ?? 0) };
  }

  async function summary(tx: TransactionPort, member: DocumentData, state: DocumentData) {
    return { schemaVersion: 1, status: member.status, revision: Number(state.revision ?? 0), pendingAccess: state.pendingAccess ?? null,
      managedSuspension: state.managedSuspension === true, deletionStatus: state.deletionStatus ?? null,
      deletionRequestReason: state.deletionRequestReason ?? null,
      canReviewDeletion: state.deletionStatus === 'requested', ...await impact(tx, root, target, role, clock()) };
  }

  if (access && data.enabled === false) {
    const initial = await store.transact(async tx => ({ ...await read(tx), receipt: await tx.get(receiptPath) }));
    if (!initial.receipt && initial.revision !== data.expectedRevision) throw changed();
    if (!initial.receipt && !initial.state.pendingAccess && initial.member.status === 'active') {
      let disabled: boolean;
      try { disabled = (await identity.read(target)).disabled; }
      catch { throw new DomainError('unavailable', 'The sign-in account could not be verified. Try again before suspending it.'); }
      if (disabled) throw new DomainError('failed-precondition', 'Sign-in was already disabled outside this workflow. Review that restriction before managing access here.');
    }
  }
  const start = await store.transact(async tx => {
    const { user, member, state, revision } = await read(tx);
    if (overview) return { result: await summary(tx, member, state) };
    const receipt = await tx.get(receiptPath);
    if (receipt) {
      if (receipt.fingerprint !== fingerprint) throw new DomainError('already-exists', 'This request was used for another account action. Refresh and try again.');
      return { result: await summary(tx, member, state) };
    }
    if (revision !== data.expectedRevision) throw changed();
    if (state.pendingAccess && (!access || state.pendingAccess !== pendingDirection)) {
      throw new DomainError('failed-precondition', 'Finish the pending account access change before starting another action.');
    }
    if (access) {
      if (Number(state.leaseUntilMillis ?? 0) > clock()) throw new DomainError('unavailable', 'An account access change is in progress. Refresh shortly.');
      if (!state.pendingAccess) {
        if (data.enabled === true && (member.status !== 'suspended' || state.managedSuspension !== true)) {
          throw new DomainError('failed-precondition', 'Only a suspension recorded here can be restored.');
        }
        if (data.enabled === false && member.status !== 'active') throw new DomainError('failed-precondition', 'Only an active account can be suspended.');
        if (data.enabled === true && (state.deletionStatus === 'approved' || (user.accountLifecycle as DocumentData | undefined)?.state === 'pendingDeletion')) {
          throw new DomainError('failed-precondition', 'This account has a pending or approved privacy action. Resolve it before restoring access.');
        }
      }
      const publicProfile = role === 'coach' && !data.enabled ? await tx.get(publicPath) : undefined;
      const nextRevision = revision + 1;
      const now = clock();
      tx.set(statePath, { ...state, revision: nextRevision, pendingAccess: pendingDirection, operation, leaseUntilMillis: now + leaseMillis,
        managedSuspension: true, accessReason: reason, accessActorId: actor.uid, updatedAtMillis: now });
      tx.set(memberPath, { ...member, status: 'suspended' });
      if (publicProfile?.status === 'published') {
        const publicRevision = Number(publicProfile.revision);
        if (!Number.isSafeInteger(publicRevision) || publicRevision < 1) throw new DomainError('failed-precondition', 'The public Coach profile needs review before suspending this account.');
        tx.set(publicPath, { ...publicProfile, status: 'inactive', revision: publicRevision + 1, updatedAtMillis: now });
      }
      return { nextRevision };
    }
    const now = clock();
    const obligations = await impact(tx, root, target, role, now);
    if (review && state.deletionStatus !== 'requested') throw new DomainError('failed-precondition', 'There is no deletion request awaiting review.');
    if (!review && ['requested', 'approved'].includes(String(state.deletionStatus))) throw new DomainError('failed-precondition', 'This account already has a deletion request or approval.');
    if (review && data.decision === 'approve') {
      if (member.status !== 'suspended' || state.managedSuspension !== true) throw new DomainError('failed-precondition', 'Suspend this account and finish signing out its devices before approving deletion.');
      if (obligations.historyLimitReached) throw new DomainError('failed-precondition', 'Account history exceeds the automatic review limit. Review bookings and transactions before proceeding.');
      if (obligations.openBookings || obligations.paymentsToReview) {
        throw new DomainError('failed-precondition', `Resolve ${obligations.openBookings} open booking(s) and ${obligations.paymentsToReview} payment(s) awaiting action before approving deletion.`);
      }
    }
    const deletionStatus = review ? (data.decision === 'approve' ? 'approved' : 'rejected') : 'requested';
    const next = { ...state, revision: revision + 1, deletionStatus, updatedAtMillis: now,
      ...(review ? { deletionReviewedBy: actor.uid, deletionReviewReason: reason, deletionReviewedAtMillis: now }
        : { deletionRequestedBy: actor.uid, deletionRequestReason: reason, deletionRequestedAtMillis: now,
          deletionReviewedBy: null, deletionReviewReason: null, deletionReviewedAtMillis: null }) };
    tx.set(statePath, next);
    tx.create(receiptPath, { schemaVersion: 1, action, actorId: actor.uid, targetId: target, reason, deletionStatus, fingerprint, createdAtMillis: now });
    return { result: { schemaVersion: 1, status: member.status, revision: next.revision, pendingAccess: null,
      managedSuspension: state.managedSuspension === true, deletionStatus,
      deletionRequestReason: review ? state.deletionRequestReason ?? null : reason,
      canReviewDeletion: deletionStatus === 'requested', ...obligations } };
  });
  if (start.result) return start.result;

  try {
    const current = await identity.read(target);
    const disabled = data.enabled !== true;
    if (current.disabled !== disabled) await identity.setDisabled(target, disabled);
    if (disabled) await identity.revoke(target);
  } catch {
    await store.transact(async tx => {
      const state = await tx.get(statePath);
      if (state?.operation === operation) tx.set(statePath, { ...state, leaseUntilMillis: 0 });
    });
    throw new DomainError('unavailable', 'Sign-in access has not been confirmed. Refresh and retry the pending account change.');
  }
  return store.transact(async tx => {
    // The operation was authorized when staged. Check that it still owns the revision before finalizing Auth's result.
    const [member, state] = await readAll(tx, [memberPath, statePath]);
    if (member?.role !== role || member.organizationId !== org || member.status !== 'suspended'
      || state?.operation !== operation || state.revision !== start.nextRevision) throw changed();
    const now = clock();
    const nextMember = { ...member, status: data.enabled === true ? 'active' : 'suspended' };
    const next = { ...state, revision: Number(state.revision) + 1, pendingAccess: null, operation: null,
      leaseUntilMillis: 0, managedSuspension: data.enabled !== true, updatedAtMillis: now };
    const result = await summary(tx, nextMember, next);
    tx.set(memberPath, nextMember);
    tx.set(statePath, next);
    tx.create(receiptPath, { schemaVersion: 1, action, actorId: actor.uid, targetId: target, reason, enabled: data.enabled, fingerprint, createdAtMillis: now });
    return result;
  });
}
