import { applyXenditRefund, membershipRefundEffect, XenditRefundGateway, xenditRefundReference } from './xendit-refund';
import type { DocumentData, DocumentStore, TransactionPort } from '../../platform/firestore/store';
import { readAll } from '../../platform/firestore/store';
import { prefetchReads } from '../../platform/firestore/prefetch-reads';
import { requireVerifiedEmail } from '../../platform/auth-context';
import { DomainError } from '../../platform/errors';
import { requiredIdentifier } from '../../platform/validation';
import { keyOf } from '../../platform/idempotency';
import { allowed, object } from '../coaching/coach-availability-contracts';
import { currentBookingMembership, requireBookingOrganization } from '../coaching/booking-validation';
import type { CoachIdentityReader } from '../coaching/coach-profile-service';
import type { BillplzGateway, SandboxBill } from './billplz-sandbox';
import { settleBookingPayment } from './booking-payment-service';
import { membershipPayment, settleMembershipPayment } from './membership-payment-service';
import { storedBooking } from '../coaching/booking-record';
import { bookingVoucherProjection } from './premium-coach-voucher';
import {matchesBookingBillReferences} from './booking-bill-reference';
import {selectedPaymentProjection} from './booking-payment-selection';
type Auth = {
    uid: string;
    token: Record<string, unknown>;
} | undefined;
type RefundOrder = {
    id: string;
    collectionId: string;
    reference: string;
    amountMinor: number;
    status: string;
};
export interface PaymentAdminDependencies {
    refundExecutionConfigured?: boolean;
    xenditRefunds?: XenditRefundGateway;
    bills: BillplzGateway;
    collectionId: string;
    refundCollectionId?: string;
    refunds?: {
        create(input: {
            reference: string;
            amountMinor: number;
            name: string;
            description: string;
        }): Promise<RefundOrder>;
        get(id: string): Promise<RefundOrder>;
    };
    readIdentity: CoachIdentityReader;
    reader: {
        list(org: string, afterId?: string): Promise<{
            id: string;
            data: DocumentData;
        }[]>;
        events(org: string, id: string): Promise<{
            id: string;
            data: DocumentData;
        }[]>;
    };
}
const path = (org: string, id: string) => `orgs/${org}/transactions/${id}`;
const invalid = () => new DomainError('failed-precondition', 'Payment review state changed. Reload and check the provider record.');
function context(auth: Auth, raw: unknown, keys: string[]) { requireVerifiedEmail(auth); const d = object(raw); allowed(d, keys); if (d.schemaVersion !== 1)
    throw invalid(); return { d, org: requiredIdentifier(d.organizationId, 'organizationId'), uid: auth!.uid }; }
async function admin(tx: TransactionPort, org: string, uid: string) { const a = await currentBookingMembership(tx, org, uid); if (a.role !== 'admin')
    throw new DomainError('permission-denied', 'Current Admin access is required.'); await requireBookingOrganization(tx, org); }
// Read commands retain every authorization phase; cache only this transaction
// attempt's independent documents. Mutation authorization stays unchanged.
async function readScope(tx: TransactionPort, org: string, uid: string, extra: string[] = []) {
    const facts = await prefetchReads(tx, [`users/${uid}`, `orgs/${org}/members/${uid}`, `orgs/${org}`, ...extra]);
    await admin(facts, org, uid);
    return facts;
}
async function readSnapshot(store: DocumentStore, org: string, id: string, uid: string) {
    return store.transact(async tx => {
        const facts = await readScope(tx, org, uid, [path(org, id)]);
        return payment(await facts.get(path(org, id)), org, id, true);
    });
}
function isMembership(d: DocumentData) { return ['MembershipPurchase', 'MembershipRenewal'].includes(String(d.kind)); }
function settle(store: DocumentStore, org: string, id: string, d: DocumentData, b: SandboxBill, deps: PaymentAdminDependencies, clock: () => number) { return isMembership(d) ? settleMembershipPayment(store, org, id, b, clock, deps.readIdentity) : settleBookingPayment(store, org, id, b, deps.readIdentity, clock); }
// Read projections accept historical terminal checkouts; mutation validation remains unchanged.
function payment(d: DocumentData | undefined, org: string, id: string, readOnly = false): DocumentData { if (d && isMembership(d)) return membershipPayment(d, org, id); if (!d || d.schemaVersion !== 1 || d.environment !== 'sandbox' || !['billplz', 'xendit'].includes(String(d.provider)) || d.organizationId !== org || d.bookingId !== id || d.currency !== 'MYR' || !Number.isSafeInteger(d.amountMinor) || Number(d.amountMinor) < 1 || !['pending', 'cleared'].includes(String(d.paymentStatus)) || !['creating', 'awaiting_payment', 'confirmed', 'reconciliation_required', ...(readOnly && d.paymentStatus === 'pending' ? ['expired', 'failed'] : [])].includes(String(d.fulfilmentStatus)))
    throw invalid(); return d; }
function projection(d: DocumentData) { return { ...Object.fromEntries(['transactionId', 'provider', 'kind', 'planName', 'refundReason', 'refundNotes', 'bookingId', 'memberId', 'coachName', 'branchName', 'amountMinor', 'currency', 'paymentStatus', 'fulfilmentStatus', 'createdAtMillis', 'updatedAtMillis', 'billId', 'resolutionReason', 'refundStatus', 'refundOrderId', 'reviewReason', 'localDate', 'startLabel', 'endLabel', 'durationMinutes', 'reviewedAtMillis', 'refundReservedAtMillis', 'refundReference', 'refundProviderStatus', 'refundFailureCode', 'refundClosedAtMillis', 'refundClosureReason'].filter(k => d[k] !== undefined).map(k => [k, d[k]])), ...((d.paymentVerifiedAtMillis ?? d.clearedAtMillis) !== undefined ? { paymentConfirmedAtMillis: d.paymentVerifiedAtMillis ?? d.clearedAtMillis } : {}) }; }
function audit(tx: TransactionPort, org: string, id: string, event: string, requestId: string, uid: string, now: number, extra: DocumentData = {}) { tx.create(`${path(org, id)}/events/${keyOf(event, requestId)}`, { schemaVersion: 1, environment: 'sandbox', event, atMillis: now, actorId: uid, ...extra }); }
async function reviewRows(store: DocumentStore, org: string, uid: string, rows: DocumentData[]) {
    return store.transact(async tx => {
        // One transaction snapshot and one RPC for this bounded page. A Member
        // may appear on many payments; read their display name only once.
        const paths = [...new Set(rows.flatMap(d => [
            ...(isMembership(d) ? [] : [`orgs/${org}/bookings/${d.bookingId}`]),
            `orgs/${org}/members/${d.memberId}`,
        ]))];
        const facts = await readScope(tx, org, uid, paths);
        const values = await readAll(facts, paths);
        const related = new Map(paths.map((path, i) => [path, values[i]]));
        const result: DocumentData[] = [];
        for (const d of rows) {
            const projected: DocumentData = { ...projection(d), ...bookingVoucherProjection(d),...selectedPaymentProjection(d), bookingId: d.bookingId ?? d.transactionId }; // Legacy Admin command routing key; kind remains explicit.
            const raw = isMembership(d) ? undefined : related.get(`orgs/${org}/bookings/${d.bookingId}`);
            if (raw && !isMembership(d)) {
                const b = storedBooking(raw, org, String(d.bookingId));
                if (b.memberId !== d.memberId || b.coachId !== d.coachId) throw invalid();
                const format = new Intl.DateTimeFormat('en-GB', { timeZone: b.timeZone, hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZoneName: 'shortOffset' });
                Object.assign(projected, { sessionLocalDate: b.localDate, sessionStartLabel: format.format(b.startAtMillis), sessionEndLabel: format.format(b.endAtMillis), sessionTimeZone: b.timeZone, bookingStatus: b.status,
                    ...(b.cancellationReason ? { cancellationReason: b.cancellationReason, cancelledAtMillis: b.resolvedAtMillis } : {}) });
            }
            const member = related.get(`orgs/${org}/members/${d.memberId}`);
            if (member?.organizationId === org && typeof member.displayName === 'string' && member.displayName.trim().length > 0 && member.displayName.length <= 120) projected.memberDisplayName = member.displayName.trim();
            result.push(projected);
        }
        return result;
    });
}
async function snapshot(store: DocumentStore, org: string, id: string, uid: string) { return store.transact(async (tx) => { await admin(tx, org, uid); return payment(await tx.get(path(org, id)), org, id); }); }
export async function listAdminBookingPayments(store: DocumentStore, auth: Auth, raw: unknown, deps: PaymentAdminDependencies) { const { d, org, uid } = context(auth, raw, ['schemaVersion', 'organizationId', 'afterId']); const afterId = d.afterId === undefined ? undefined : requiredIdentifier(d.afterId, 'afterId'); await store.transact(tx => readScope(tx, org, uid)); const rows = await deps.reader.list(org, afterId); if (rows.length > 21)
    throw invalid(); await store.transact(tx => readScope(tx, org, uid)); return { schemaVersion: 1, records: await reviewRows(store, org, uid, rows.slice(0, 20).filter(r => r.data.environment === 'sandbox' && ['billplz', 'xendit'].includes(String(r.data.provider))).map(r => payment(r.data, org, r.id, true))), ...(rows.length > 20 ? { nextAfterId: rows[19].id } : {}) }; }
export async function getAdminBookingPayment(store: DocumentStore, auth: Auth, raw: unknown, deps: PaymentAdminDependencies) { const { d, org, uid } = context(auth, raw, ['schemaVersion', 'organizationId', 'bookingId']); const id = requiredIdentifier(d.bookingId, 'bookingId'); await readSnapshot(store, org, id, uid); const events = await deps.reader.events(org, id); const p = await readSnapshot(store, org, id, uid); return { schemaVersion: 1, payment: (await reviewRows(store, org, uid, [p]))[0], events: events.map(r => ({ id: r.id, ...Object.fromEntries(['event', 'atMillis', 'actorId', 'reason'].filter(k => r.data[k] !== undefined).map(k => [k, r.data[k]])) })), refundExecutionAvailable: p.provider === 'billplz' && !isMembership(p) && (deps.refundExecutionConfigured ?? (!!deps.refunds && !!deps.refundCollectionId)) }; }
function eligible(d: DocumentData) { if (d.paymentStatus !== 'cleared' || d.fulfilmentStatus !== 'reconciliation_required')
    throw invalid(); }
function matchBill(b: SandboxBill, d: DocumentData, org: string, id: string, collectionId: string) { if (b.id !== d.billId || b.collection_id !== collectionId || b.amount !== d.amountMinor || (isMembership(d) ? b.reference_1 !== id || b.reference_2 !== org : !matchesBookingBillReferences(b,d,org,id)))
    throw invalid(); }
function paid(b: SandboxBill, d: DocumentData) { if (!b.paid || b.state !== 'paid' || b.paid_amount !== d.amountMinor)
    throw invalid(); }
function note(d: DocumentData) { if (typeof d.reason !== 'string' || d.reason.trim().length < 5 || d.reason.trim().length > 500 || /[\x00-\x1f\x7f]/.test(d.reason))
    throw new DomainError('invalid-argument', 'Enter a reason of 5–500 characters.'); return d.reason.trim(); }
async function applyOrder(store: DocumentStore, org: string, id: string, uid: string, order: RefundOrder, deps: PaymentAdminDependencies, requestId: string, reason: string, fingerprint: string, clock: () => number) { return store.transact(async (tx) => { await admin(tx, org, uid); const d = payment(await tx.get(path(org, id)), org, id); const resultPath = `${path(org, id)}/adminResults/${keyOf(requestId)}`; const prior = await tx.get(resultPath); const receiptPath = `${path(org, id)}/adminCommands/${requestId}`; const receipt = await tx.get(receiptPath); if (receipt && receipt.fingerprint !== fingerprint)
    throw new DomainError('already-exists', 'Request belongs to another review action.'); if (prior)
    return; eligible(d); if (order.collectionId !== deps.refundCollectionId || order.collectionId !== d.refundCollectionId || order.reference !== d.refundReference || order.amountMinor !== d.amountMinor || (d.refundOrderId && d.refundOrderId !== order.id) || !['processing', 'uncertain', 'completed', 'failed'].includes(String(d.refundStatus)))
    throw invalid(); if (['completed', 'failed'].includes(String(d.refundStatus)))
    return; const status = order.status === 'completed' ? 'completed' : order.status === 'refunded' ? 'failed' : 'processing'; const now = clock(); tx.set(path(org, id), { ...d, refundStatus: status, refundOrderId: order.id, refundProviderStatus: order.status, updatedAtMillis: now }); if (!receipt)
    tx.create(receiptPath, { fingerprint, atMillis: now, actorId: uid }); tx.create(resultPath, { atMillis: now, actorId: uid }); audit(tx, org, id, 'refund_' + status, requestId, uid, now, { reason }); }); }
export async function manageAdminBookingPayment(store: DocumentStore, auth: Auth, raw: unknown, deps: PaymentAdminDependencies, clock = Date.now) {
    const { d, org, uid } = context(auth, raw, ['schemaVersion', 'organizationId', 'bookingId', 'requestId', 'action', 'reason', 'billId', 'refundOrderId']);
    const id = requiredIdentifier(d.bookingId, 'bookingId'), requestId = requiredIdentifier(d.requestId, 'requestId'), action = String(d.action);
    if (!['verify', 'recover_bill', 'approve_refund', 'reject_refund', 'execute_refund', 'check_refund', 'recover_refund', 'close_refund'].includes(action))
        throw new DomainError('invalid-argument', 'Unsupported payment action.');
    const reason = ['verify', 'check_refund'].includes(action) ? 'Provider status checked by Admin' : note(d);
    const receipt = `${path(org, id)}/adminCommands/${requestId}`, fingerprint = keyOf(action, reason, d.billId ?? null, d.refundOrderId ?? null);
    const initial = await store.transact(async (tx) => { await admin(tx, org, uid); const p = payment(await tx.get(path(org, id)), org, id), old = await tx.get(receipt); if (old && old.fingerprint !== fingerprint)
        throw new DomainError('already-exists', 'Request belongs to another review action.'); return { p, replay: !!old }; });
    const result = () => getAdminBookingPayment(store, auth, { schemaVersion: 1, organizationId: org, bookingId: id }, deps);
    if (action === 'close_refund') {
        await store.transact(async tx => {
            await admin(tx, org, uid);
            const p = payment(await tx.get(path(org, id)), org, id);
            const old = await tx.get(receipt);
            if (old && old.fingerprint !== fingerprint) throw invalid();
            if (old) return;
            if (p.provider !== 'xendit' || p.paymentStatus !== 'cleared' ||
                p.refundStatus !== 'failed' || p.refundFailureCode !== 'REFUND_NOT_SUPPORTED' ||
                p.refundOrderId) throw invalid();
            if (p.refundClosedAtMillis !== undefined) return;
            const now = clock();
            tx.set(path(org, id), { ...p, refundClosedAtMillis: now, refundClosedBy: uid,
                refundClosureReason: reason, refundReviewRequired: false, updatedAtMillis: now });
            tx.create(receipt, { fingerprint, atMillis: now, actorId: uid });
            audit(tx, org, id, 'refund_closed_no_transfer', requestId, uid, now, { reason });
        });
        return result();
    }
    if (initial.p.provider === 'xendit' && deps.xenditRefunds && ['approve_refund', 'check_refund', 'recover_refund'].includes(action)) {
        const gateway = deps.xenditRefunds;
        if (action === 'check_refund' || action === 'recover_refund') {
            const refundId = action === 'recover_refund' ? d.refundOrderId : initial.p.refundOrderId;
            await applyXenditRefund(store, org, id, await gateway.get(refundId), clock());
            return result();
        }
        if (initial.replay || initial.p.refundReference) return result();
        eligible(initial.p);
        const original = await gateway.originalPayment(org, id, initial.p);
        const reference = xenditRefundReference(org, id);
        const newRequest = await store.transact(async tx => {
            await admin(tx, org, uid);
            const p = payment(await tx.get(path(org, id)), org, id);
            const old = await tx.get(receipt);
            if (old && old.fingerprint !== fingerprint) throw invalid();
            if (old || p.refundReference) return false;
            eligible(p);
            if (p.billId !== initial.p.billId || p.amountMinor !== initial.p.amountMinor || p.provider !== 'xendit') throw invalid();
            if (isMembership(p)) {
                const account = await tx.get('orgs/' + org + '/membershipAccounts/' + p.memberId);
                if (account?.pendingTransactionId || account?.refundInProgress) throw invalid();
                await membershipRefundEffect(tx, org, id, p);
                if (account) tx.set('orgs/' + org + '/membershipAccounts/' + p.memberId, { ...account, refundInProgress: id });
            } else {
                const booking = await tx.get('orgs/' + org + '/bookings/' + id);
                if (booking && !['cancelled','expired','refunded'].includes(String(booking.status))) throw invalid();
            }
            tx.set(path(org, id), { ...p, refundStatus: 'processing', refundReference: reference,
                refundPaymentId: original, refundReservedAtMillis: clock(), reviewReason: reason, reviewedBy: uid });
            tx.create(receipt, { fingerprint, atMillis: clock(), actorId: uid });
            audit(tx, org, id, 'refund_reserved', requestId, uid, clock(), { reason });
            return true;
        });
        if (!newRequest) return result();
        const response = await gateway.create(reference, original, Number(initial.p.amountMinor)).catch(() => null);
        if (response && !response.rejected) {
            await applyXenditRefund(store, org, id, response, clock());
        } else {
            await store.transact(async tx => {
                const p = await tx.get(path(org, id));
                if (p?.refundStatus !== 'processing' || p.refundOrderId) return;
                const accountPath = 'orgs/' + org + '/membershipAccounts/' + p.memberId;
                const account = response && isMembership(p) ? await tx.get(accountPath) : undefined;
                if (account?.refundInProgress === id) tx.set(accountPath, { ...account, refundInProgress: null });
                tx.set(path(org, id), { ...p, refundStatus: response ? 'failed' : 'uncertain',
                    refundFailureCode: response?.rejected ?? 'PROVIDER_OUTCOME_UNKNOWN', updatedAtMillis: clock() });
            });
        }
        return result();
    }
    if (initial.p.provider === 'xendit' && !['approve_refund', 'reject_refund'].includes(action)) {
        throw new DomainError('failed-precondition', 'This action is not available for this payment.');
    }
    if (initial.replay) {
        if (action === 'verify' || action === 'recover_bill') {
            const boundId = requiredIdentifier(initial.p.billId, 'billId');
            const b = await deps.bills.get(boundId);
            matchBill(b, initial.p, org, id, deps.collectionId);
            await snapshot(store, org, id, uid);
            await settle(store, org, id, initial.p, b, deps, clock);
        }
        return result();
    }
    if (action === 'approve_refund' || action === 'reject_refund') {
        await store.transact(async (tx) => { await admin(tx, org, uid); const p = payment(await tx.get(path(org, id)), org, id), old = await tx.get(receipt); if (old) {
            if (old.fingerprint !== fingerprint)
                throw invalid();
            return;
        } eligible(p); if (p.refundOrderId || p.refundReservedAtMillis || ['processing', 'uncertain', 'completed', 'failed'].includes(String(p.refundStatus)))
            throw invalid(); const status = action === 'approve_refund' ? 'approved' : 'rejected', now = clock(); tx.set(path(org, id), { ...p, refundStatus: status, reviewReason: reason, reviewedBy: uid, reviewedAtMillis: now, updatedAtMillis: now }); tx.create(receipt, { fingerprint, atMillis: now, actorId: uid }); audit(tx, org, id, 'refund_' + status, requestId, uid, now, { reason }); });
        return result();
    }
    if (action === 'verify' || action === 'recover_bill') {
        const billId = action === 'recover_bill' ? requiredIdentifier(d.billId, 'billId') : requiredIdentifier(initial.p.billId, 'billId');
        const b = await deps.bills.get(billId);
        await store.transact(async (tx) => { await admin(tx, org, uid); const p = payment(await tx.get(path(org, id)), org, id), old = await tx.get(receipt); if (old) {
            if (old.fingerprint !== fingerprint)
                throw invalid();
            return;
        } matchBill(b, { ...p, billId }, org, id, deps.collectionId); if (action === 'recover_bill') {
            if (p.billId || p.paymentStatus !== 'pending' || p.fulfilmentStatus !== 'reconciliation_required' || p.resolutionReason !== 'bill_creation_uncertain')
                throw invalid();
            tx.set(path(org, id), { ...p, billId, collectionId: b.collection_id, ...(isMembership(p) ? { checkoutUrl: b.url } : {}), updatedAtMillis: clock() });
        } tx.create(receipt, { fingerprint, atMillis: clock(), actorId: uid }); audit(tx, org, id, action === 'verify' ? 'provider_checked' : 'bill_recovered', requestId, uid, clock(), { reason }); });
        // Existing settlement performs all trusted hold/lock checks; recovery never creates another bill.
        await settle(store, org, id, initial.p, b, deps, clock);
        return result();
    }
    if (isMembership(initial.p)) throw new DomainError('failed-precondition', 'Membership refund execution awaits provider resolution and entitlement reversal policy. No transfer was sent.');
    if (!deps.refunds || !deps.refundCollectionId)
        throw new DomainError('unavailable', 'Sandbox Payment Order collection is not configured. No refund was sent.');
    if (action === 'check_refund' || action === 'recover_refund') {
        eligible(initial.p);
        if (!['processing', 'uncertain'].includes(String(initial.p.refundStatus)))
            throw invalid();
        const rawOrderId = action === 'recover_refund' ? d.refundOrderId : (initial.p.refundOrderId ?? d.refundOrderId);
        if (!rawOrderId || typeof rawOrderId !== 'string' || !rawOrderId.trim()) {
            throw new DomainError('failed-precondition', 'Payment Order ID is required to check status. Use Recover Payment Order to attach the provider order ID.');
        }
        const orderId = requiredIdentifier(rawOrderId, 'refundOrderId');
        const order = await deps.refunds.get(orderId);
        await applyOrder(store, org, id, uid, order, deps, requestId, reason, fingerprint, clock);
        return result();
    }
    eligible(initial.p);
    if (initial.p.refundStatus !== 'approved')
        throw invalid();
    const b = await deps.bills.get(requiredIdentifier(initial.p.billId, 'billId'));
    matchBill(b, initial.p, org, id, deps.collectionId);
    paid(b, initial.p);
    const reserved = await store.transact(async (tx) => { await admin(tx, org, uid); const p = payment(await tx.get(path(org, id)), org, id), old = await tx.get(receipt); if (old) {
        if (old.fingerprint !== fingerprint)
            throw invalid();
        return false;
    } eligible(p); if (p.refundStatus !== 'approved' || p.billId !== b.id || p.amountMinor !== b.paid_amount)
        throw invalid(); const now = clock(); tx.set(path(org, id), { ...p, refundStatus: 'processing', refundReference: 'refund-' + id, refundCollectionId: deps.refundCollectionId, refundReservedAtMillis: now, updatedAtMillis: now }); tx.create(receipt, { fingerprint, atMillis: now, actorId: uid }); audit(tx, org, id, 'refund_reserved', requestId, uid, now, { reason }); return true; });
    if (!reserved)
        return result();
    let order: RefundOrder;
    try {
        order = await deps.refunds.create({ reference: 'refund-' + id, amountMinor: Number(initial.p.amountMinor), name: 'GainPath Sandbox Refund', description: 'Sandbox booking refund ' + id });
    }
    catch (err) {
        console.error('[SANDBOX_REFUND_CREATE_ERROR]', (err as Error)?.name || 'Error');
        await store.transact(async (tx) => { const p = payment(await tx.get(path(org, id)), org, id); if (p.refundStatus !== 'processing' || p.refundOrderId)
            return; tx.set(path(org, id), { ...p, refundStatus: 'uncertain', updatedAtMillis: clock() }); audit(tx, org, id, 'refund_uncertain', requestId, uid, clock(), { reason: 'Provider result uncertain; recover the original order. Do not resend.' }); });
        return result();
    }
    // A lost Admin session cannot authorize another payout. The already-issued order is retained for later review.
    await store.transact(async (tx) => { const p = payment(await tx.get(path(org, id)), org, id); if (order.collectionId !== deps.refundCollectionId || order.collectionId !== p.refundCollectionId || order.reference !== p.refundReference || order.amountMinor !== p.amountMinor)
        throw invalid(); if (!p.refundOrderId && p.refundStatus === 'processing')
        tx.set(path(org, id), { ...p, refundOrderId: order.id, updatedAtMillis: clock() }); });
    let verified: RefundOrder;
    try {
        verified = await deps.refunds.get(order.id);
    }
    catch {
        return result();
    }
    await applyOrder(store, org, id, uid, verified, deps, requestId, reason, fingerprint, clock);
    return result();
}
