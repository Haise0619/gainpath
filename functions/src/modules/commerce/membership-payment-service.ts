import { requireVerifiedEmail } from '../../platform/auth-context';
import { DomainError } from '../../platform/errors';
import type { DocumentData, DocumentStore, TransactionPort } from '../../platform/firestore/store';
import { keyOf } from '../../platform/idempotency';
import { requiredIdentifier } from '../../platform/validation';
import { allowed, object } from '../coaching/coach-availability-contracts';
import { currentBookingMembership, requireBookingOrganization } from '../coaching/booking-validation';
import type { BillplzGateway, SandboxBill } from './billplz-sandbox';
import { materializeMembershipBill, membershipBillingPath, membershipBillingView, paidMembershipBill, pendingMembershipBill } from './membership-billing';
import { xenditBookingReference } from './xendit-booking';

import type { CoachIdentityReader } from '../coaching/coach-profile-service';
import { isSupportedPaidPlan, MembershipCheckoutError } from './membership-plan-registry';
import { assertMembershipLifecycle, membershipAccountAt, readMembershipEntitlement, readMembershipTermReceipt, scheduledMembershipUpgrade } from './membership-entitlement';
import { preparePremiumCoachVoucherTerm } from './premium-coach-voucher';

function matchesMembershipReference(bill: SandboxBill, provider: unknown, org: string, id: string) {
  return provider === 'xendit'
    ? bill.collection_id === 'xendit' && bill.reference_1 === xenditBookingReference(org, id)
    : bill.reference_1 === id && bill.reference_2 === org;
}

type Auth = { uid: string; token: Record<string, unknown> } | undefined;
const DAY = 86400000;
const TERM = 30 * DAY;
const UPGRADE_QUOTE_VALIDITY = 5 * 60000;
const root = (org: string) => `orgs/${org}`;
const accountPath = (org: string, uid: string) => `${root(org)}/membershipAccounts/${uid}`;
const paymentPath = (org: string, id: string) => `${root(org)}/transactions/${id}`;
const upgradeQuotePath = (org: string, uid: string, mode: string) => `${root(org)}/membershipUpgradeQuotes/${keyOf(uid, mode)}`;
const checkoutRecoveryPath = (org: string, id: string) => `${root(org)}/membershipCheckoutRecoveries/${id}`;
const unavailable = () => new DomainError('failed-precondition', 'Membership configuration or payment state unavailable. Refresh or contact Admin.');
function context(auth: Auth, raw: unknown, keys: string[]) {
  requireVerifiedEmail(auth);
  const d = object(raw); allowed(d, ['schemaVersion', 'organizationId', ...keys]);
  if (d.schemaVersion !== 1) throw unavailable();
  return { d, org: requiredIdentifier(d.organizationId, 'organizationId'), uid: auth!.uid };
}
export async function member(tx: TransactionPort, org: string, uid: string, auth?: Auth, sessionRequired = true) {
  const m = await currentBookingMembership(tx, org, uid);
  if (m.role !== 'member') throw new DomainError('permission-denied', 'Current Member access required.');
  const user = await tx.get(`users/${uid}`);
  if (user === undefined) throw new DomainError('permission-denied', 'Current Member access required.');
  assertMembershipLifecycle(user, auth?.token.auth_time, sessionRequired);
  await requireBookingOrganization(tx, org); // No branch restrictions on membership.
}
export function membershipPlan(id: string, d: DocumentData | undefined) {
  if (!isSupportedPaidPlan(id)) throw new MembershipCheckoutError('unsupported_plan', 'This membership plan is not supported.');
  if (!d || d.active !== true || d.currency !== 'MYR' || !Number.isSafeInteger(d.amountMinor) || Number(d.amountMinor) < 1
      || !Number.isSafeInteger(d.durationDays) || Number(d.durationDays) !== 30
      || typeof d.name !== 'string' || !d.name.trim() || typeof d.version !== 'string' || !d.version
      || !Array.isArray(d.benefits) || !d.benefits.every(x => typeof x === 'string' && x.length <= 500)) throw unavailable();
  return { planId: id, name: d.name, amountMinor: Number(d.amountMinor), currency: 'MYR', durationDays: Number(d.durationDays), benefits: d.benefits, version: d.version };
}
function upgradeMode(value: unknown) {
  if (value === undefined || value === 'immediate' || value === 'next_term') return value;
  throw new MembershipCheckoutError('upgrade_unavailable', 'Choose a supported membership upgrade.');
}

function futureUpgrade(account: DocumentData | undefined, now: number) {
  const scheduled = scheduledMembershipUpgrade(account);
  return scheduled && Number(scheduled.startsAtMillis) > now ? scheduled : undefined;
}

async function quote(tx: TransactionPort, org: string, d: DocumentData, now: number, auth: Auth, quotedAt = now) {
  const id = requiredIdentifier(d.planId, 'planId');
  const plan = membershipPlan(id, await tx.get(`${root(org)}/membershipPlans/${id}`));
  const mode = upgradeMode(d.upgradeMode);
  if (mode) {
    const { account, entitlement } = await readMembershipEntitlement(tx, auth, org, now);
    if (futureUpgrade(account, now)) throw new MembershipCheckoutError('upgrade_already_scheduled', 'Premium is already scheduled.');
    if (id !== 'premium' || entitlement.effectiveTier !== 'basic' || !account) {
      throw new MembershipCheckoutError('upgrade_unavailable', 'An active Basic membership is required for this upgrade.');
    }
    if (d.promoCode !== undefined && d.promoCode !== '') {
      throw new MembershipCheckoutError('promo_invalid', 'Promo codes do not apply to membership upgrades.');
    }
    const basicExpiresAtMillis = Number(account.expiresAtMillis);
    const quoteExpiresAtMillis = Math.min(quotedAt + UPGRADE_QUOTE_VALIDITY, basicExpiresAtMillis);
    if (!Number.isSafeInteger(quotedAt) || quotedAt <= 0 || quotedAt > now || now >= quoteExpiresAtMillis) {
      throw new MembershipCheckoutError('quote_expired', 'The upgrade quote has expired. Review a fresh quote.');
    }
    const basic = mode === 'immediate' ? membershipPlan('basic', await tx.get(`${root(org)}/membershipPlans/basic`)) : undefined;
    const difference = Math.max(0, plan.amountMinor - (basic?.amountMinor ?? plan.amountMinor));
    const upgradeChargeMinor = Number((BigInt(difference) * BigInt(basicExpiresAtMillis - quotedAt) + BigInt(TERM / 2)) / BigInt(TERM));
    const amountMinor = plan.amountMinor + upgradeChargeMinor;
    const expiresAtMillis = basicExpiresAtMillis + TERM;
    if (!Number.isSafeInteger(amountMinor) || expiresAtMillis > 8640000000000000) throw unavailable();
    const digest = keyOf('membership-upgrade-v1', org, auth!.uid, mode, account.lastTransactionId, basicExpiresAtMillis,
      quotedAt, plan.version, plan.amountMinor, basic?.version, basic?.amountMinor, amountMinor);
    return { value: { ...plan, upgradeMode: mode, amountMinor, baseAmountMinor: amountMinor,
      premiumTermAmountMinor: plan.amountMinor, upgradeChargeMinor, basicExpiresAtMillis, expiresAtMillis,
      startsAtMillis: mode === 'next_term' ? basicExpiresAtMillis : quotedAt, quoteExpiresAtMillis,
      quoteId: digest }, promo: undefined, code: undefined, sourceTransactionId: String(account.lastTransactionId) };
  }
  let promo: DocumentData | undefined, code: string | undefined;
  if (d.promoCode !== undefined && d.promoCode !== '') {
    if (typeof d.promoCode !== 'string' || !/^[A-Z0-9_-]{1,64}$/.test(d.promoCode)) throw new DomainError('invalid-argument', 'Invalid promo code.');
    code = d.promoCode;
    promo = await tx.get(`${root(org)}/promoCodes/${code}`);
    if (d.quoteId !== undefined && promo?.active === true && Number.isSafeInteger(promo.validToMillis) && now >= Number(promo.validToMillis)) {
      throw new MembershipCheckoutError('quote_expired', 'The quoted promo has expired. Review a fresh quote.');
    }
    if (!promo || promo.active !== true || !Number.isSafeInteger(promo.validFromMillis) || !Number.isSafeInteger(promo.validToMillis)
        || now < Number(promo.validFromMillis) || now >= Number(promo.validToMillis)
        || !Number.isSafeInteger(promo.maxRedemptions) || !Number.isSafeInteger(promo.currentRedemptions)
        || Number(promo.currentRedemptions) < 0 || Number(promo.currentRedemptions) >= Number(promo.maxRedemptions)
        || typeof promo.discountPercent !== 'number' || !Number.isFinite(promo.discountPercent) || promo.discountPercent <= 0 || promo.discountPercent >= 100
        || !Array.isArray(promo.planIds) || !promo.planIds.includes(id)) throw new MembershipCheckoutError('promo_invalid', 'Invalid, expired, exhausted or inapplicable promo code.');
  }
  const amountMinor = Math.round(plan.amountMinor * (1 - Number(promo?.discountPercent ?? 0) / 100));
  if (amountMinor < 1) throw unavailable();
  return { value: { ...plan, baseAmountMinor: plan.amountMinor, amountMinor, quoteId: keyOf(id, plan.version, plan.amountMinor, amountMinor, plan.durationDays, code ?? ''), ...(code ? { promoCode: code } : {}) }, promo, code };
}
export async function membershipQuote(store: DocumentStore, auth: Auth, raw: unknown, clock = Date.now) {
  const { d, org, uid } = context(auth, raw, ['planId', 'promoCode', 'upgradeMode']);
  return store.transact(async tx => {
    await member(tx, org, uid, auth);
    const quotedAtMillis = clock();
    if (d.upgradeMode === undefined && d.planId === 'premium') {
      requireUpgradeSelection(membershipAccountAt(await tx.get(accountPath(org, uid)), quotedAtMillis), quotedAtMillis);
    }
    const { value } = await quote(tx, org, d, quotedAtMillis, auth);
    if ('upgradeMode' in value && value.upgradeMode) {
      tx.set(upgradeQuotePath(org, uid, value.upgradeMode), { quoteId: value.quoteId, quotedAtMillis });
    }
    return value;
  });
}

function requireUpgradeSelection(account: DocumentData | undefined, now: number) {
  if (account?.planId === 'basic' && Number(account.expiresAtMillis) > now) {
    throw new MembershipCheckoutError('upgrade_unavailable', 'Choose a Premium upgrade option in the current GainPath app.');
  }
}
export function membershipPayment(d: DocumentData | undefined, org: string, id: string): DocumentData {
  if (!d || d.organizationId !== org || d.transactionId !== id || !['MembershipPurchase', 'MembershipRenewal'].includes(String(d.kind))
      || d.environment !== 'sandbox' || !['billplz', 'xendit'].includes(String(d.provider)) || d.currency !== 'MYR' || typeof d.memberId !== 'string'
      || !Number.isSafeInteger(d.amountMinor) || Number(d.amountMinor) < 1 || !Number.isSafeInteger(d.durationDays) || Number(d.durationDays) < 1) throw unavailable();
  return d;
}
export function membershipPaymentView(d: DocumentData) {
  return Object.fromEntries(['transactionId', 'organizationId', 'memberId', 'kind', 'planId', 'planName', 'benefits', 'amountMinor', 'baseAmountMinor', 'currency', 'durationDays', 'paymentStatus', 'fulfilmentStatus', 'checkoutUrl', 'billingId', 'billId', 'createdAtMillis', 'checkoutExpiresAtMillis', 'clearedAtMillis', 'expiresAtMillis', 'refundStatus', 'refundFailureCode', 'refundReason', 'refundNotes', 'reviewReason', 'resolutionReason', 'invoiceStatus', 'promoCode', 'upgradeExpiresAtMillis', 'upgradeMode', 'upgradeChargeMinor', 'premiumTermAmountMinor', 'basicExpiresAtMillis', 'startsAtMillis'].filter(k => d[k] !== undefined).map(k => [k, d[k]]));
}
function event(tx: TransactionPort, org: string, id: string, name: string, now: number, extra: DocumentData = {}) {
  tx.set(`${paymentPath(org, id)}/events/${keyOf(name)}`, { event: name, atMillis: now, ...extra });
}
export async function createMembershipPayment(store: DocumentStore, auth: Auth, raw: unknown, gateway: BillplzGateway, clock = Date.now) {
  const { d, org, uid } = context(auth, raw, ['planId', 'promoCode', 'requestId', 'intent', 'quoteId', 'upgradeMode', 'billingId']);
  const requestId = requiredIdentifier(d.requestId, 'requestId');
  if (!['purchase', 'renewal'].includes(String(d.intent))) throw unavailable();
  const mode = upgradeMode(d.upgradeMode);
  if (d.billingId !== undefined && (typeof d.billingId !== 'string' || !/^[a-f0-9]{64}$/.test(d.billingId) || d.intent !== 'renewal' || d.promoCode || mode)) throw unavailable();
  if (mode && (d.intent !== 'purchase' || typeof d.quoteId !== 'string' || !/^[a-f0-9]{64}$/.test(d.quoteId))) {
    throw new MembershipCheckoutError('quote_changed', 'Verify the upgrade price before paying.');
  }
  const id = `membership_${keyOf(uid, requestId)}`;
  const fingerprint = keyOf(d.planId, d.promoCode ?? '', d.intent, d.quoteId ?? '', ...(mode ? [mode] : []), ...(d.billingId ? [d.billingId] : []));
  if (gateway.provider === 'xendit') {
    const expired = await store.transact(async tx => {
      await member(tx, org, uid, auth);
      const account = await tx.get(accountPath(org, uid));
      const pendingId = account?.pendingTransactionId;
      if (typeof pendingId !== 'string' || !pendingId || pendingId === id) return;
      const pending = await tx.get(paymentPath(org, pendingId));
      if (pending?.memberId === uid && pending.provider === 'xendit' &&
          pending.paymentStatus === 'pending' && pending.fulfilmentStatus === 'awaiting_payment' &&
          Number(pending.checkoutExpiresAtMillis) <= clock() && typeof pending.billId === 'string') {
        return { transactionId: pendingId, billId: pending.billId };
      }
    });
    if (expired) {
      const bill = await gateway.get(expired.billId);
      // Keep a payable or uncertain session attached to the original order.
      if (bill.state === 'deleted') await settleMembershipPayment(store, org, expired.transactionId, bill, clock);
    }
  }
  const reserved = await store.transact(async tx => {
    await member(tx, org, uid, auth);
    const old = await tx.get(paymentPath(org, id));
    if (old) {
      const prior = membershipPayment(old, org, id);
      if (prior.memberId !== uid) throw new DomainError('permission-denied', 'Own membership payment required.');
      if (prior.fingerprint !== fingerprint) throw new DomainError('already-exists', 'Checkout request already used.');
      return { p: prior, create: false };
    }
    const recovery = await tx.get(checkoutRecoveryPath(org, id));
    if (recovery) {
      if (recovery.organizationId !== org || recovery.memberId !== uid) throw new DomainError('permission-denied', 'Own membership payment required.');
      if (recovery.fingerprint !== fingerprint) throw new DomainError('already-exists', 'Checkout request already used.');
      const target = requiredIdentifier(recovery.transactionId, 'transactionId');
      const payment = membershipPayment(await tx.get(paymentPath(org, target)), org, target);
      if (payment.memberId !== uid) throw new DomainError('permission-denied', 'Own membership payment required.');
      return { p: payment, create: false, recovered: recovery.orderChanged === true };
    }
    const a = await tx.get(accountPath(org, uid));
    if (a?.refundInProgress) throw new DomainError('failed-precondition', 'A membership refund is in progress.');
    // A new client request ID cannot bypass an unresolved checkout.
    if (typeof a?.pendingTransactionId === 'string' && a.pendingTransactionId) {
      const pending = membershipPayment(await tx.get(paymentPath(org, a.pendingTransactionId)), org, a.pendingTransactionId);
      if (pending.memberId !== uid) throw new DomainError('permission-denied', 'Own membership payment required.');
      if (pending.paymentStatus !== 'cleared' && !['expired', 'failed'].includes(String(pending.fulfilmentStatus))) {
        const orderChanged = pending.fingerprint !== fingerprint;
        tx.create(checkoutRecoveryPath(org, id), { transactionId: pending.transactionId, organizationId: org, memberId: uid, fingerprint, orderChanged });
        return { p: pending, create: false, recovered: orderChanged };
      }
    }
    const now = clock();
    if (futureUpgrade(a, now)) throw new MembershipCheckoutError('upgrade_already_scheduled', 'Premium is already scheduled.');
    const current = membershipAccountAt(a, now);
    const billing = d.billingId === undefined ? undefined : pendingMembershipBill(
      await tx.get(membershipBillingPath(org, uid)), d.billingId, d.planId, current?.expiresAtMillis);
    if (d.billingId !== undefined && (!billing || billing.dueAtMillis > now)) throw new DomainError('failed-precondition', 'Refresh the renewal bill before paying.');
    if (!mode && d.planId === 'premium') requireUpgradeSelection(current, now);
    const issuedQuote = mode && await tx.get(upgradeQuotePath(org, uid, mode));
    if (mode && (!issuedQuote || issuedQuote.quoteId !== d.quoteId)) {
      throw new MembershipCheckoutError('quote_changed', 'Verify the current upgrade price before paying.');
    }
    const q = await quote(tx, org, d, now, auth, issuedQuote ? Number(issuedQuote.quotedAtMillis) : now);
    const user = await tx.get(`users/${uid}`);
    if (d.quoteId !== undefined && d.quoteId !== q.value.quoteId) throw new MembershipCheckoutError('quote_changed', 'Plan or promo pricing changed. Review a fresh quote.');
    if (typeof user?.email !== 'string' || !user.email.includes('@')) throw unavailable();
    if (d.intent === 'renewal' && current?.planId !== d.planId) throw new DomainError('failed-precondition', 'Renew your current plan.');
    if (!mode && Number(current?.expiresAtMillis ?? 0) > now && current?.planId !== d.planId) throw new DomainError('failed-precondition', 'Active plan changes require an Admin policy.');
    const p = { schemaVersion: 1, organizationId: org, transactionId: id, memberId: uid, kind: d.intent === 'renewal' ? 'MembershipRenewal' : 'MembershipPurchase',
      environment: 'sandbox', provider: gateway.provider ?? 'billplz', planId: d.planId, planName: q.value.name, planVersion: q.value.version, benefits: q.value.benefits,
      amountMinor: billing?.amountMinor ?? q.value.amountMinor, baseAmountMinor: billing?.amountMinor ?? q.value.baseAmountMinor,
      ...(billing ? { billingId: billing.id, billingDueAtMillis: billing.dueAtMillis } : {}), currency: 'MYR', durationDays: q.value.durationDays,
      ...(q.code ? { promoCode: q.code } : {}), paymentStatus: 'pending', fulfilmentStatus: 'creating', invoiceStatus: 'pending',
      ...('upgradeMode' in q.value ? { upgradeMode: q.value.upgradeMode, upgradeChargeMinor: q.value.upgradeChargeMinor,
        premiumTermAmountMinor: q.value.premiumTermAmountMinor, basicExpiresAtMillis: q.value.basicExpiresAtMillis,
        sourceTransactionId: q.sourceTransactionId } : {}),
      createdAtMillis: now, updatedAtMillis: now,
      checkoutExpiresAtMillis: mode === 'immediate' ? Math.min(now + 30 * 60000, Number(current?.expiresAtMillis)) : now + 30 * 60000, fingerprint };
    // Capacity counts allocated checkouts conservatively. Never release an uncertain provider attempt.
    if (q.promo && q.code) tx.set(`${root(org)}/promoCodes/${q.code}`, { ...q.promo, currentRedemptions: Number(q.promo.currentRedemptions) + 1 });
    tx.create(paymentPath(org, id), p);
    tx.set(accountPath(org, uid), { ...a, organizationId: org, memberId: uid, pendingTransactionId: id });
    event(tx, org, id, 'checkout_reserved', now);
    return { p, create: true, email: user.email, name: typeof user.displayName === 'string' && user.displayName ? user.displayName : 'Member' };
  });
  if (!reserved.create) return { ...membershipPaymentView(reserved.p), ...(reserved.recovered ? { recoveredPendingCheckout: true } : {}) };
  let bill: SandboxBill;
  try {
    bill = await gateway.create({ amountMinor: Number(reserved.p.amountMinor), name: reserved.name!, email: reserved.email!, reference: id, organizationId: org, ...(gateway.provider === 'xendit' ? { chooseMethodAtCheckout: true } : {}), description: `Membership: ${reserved.p.planName}` });
    if (!matchesMembershipReference(bill, reserved.p.provider, org, id) || bill.amount !== reserved.p.amountMinor || !bill.collection_id) throw unavailable();
  } catch {
    return store.transact(async tx => {
      const p = membershipPayment(await tx.get(paymentPath(org, id)), org, id);
      const next = { ...p, fulfilmentStatus: 'reconciliation_required', resolutionReason: 'bill_creation_uncertain', updatedAtMillis: clock() };
      tx.set(paymentPath(org, id), next); return membershipPaymentView(next);
    });
  }
  return store.transact(async tx => {
    const p = membershipPayment(await tx.get(paymentPath(org, id)), org, id);
    const next = { ...p, billId: bill.id, collectionId: bill.collection_id, checkoutUrl: bill.url, fulfilmentStatus: 'awaiting_payment', updatedAtMillis: clock() };
    tx.set(paymentPath(org, id), next); event(tx, org, id, 'bill_created', clock());
    return membershipPaymentView(next);
  });
}
export async function settleMembershipPayment(store: DocumentStore, org: string, id: string, bill: SandboxBill, clock = Date.now, readIdentity?: CoachIdentityReader) {
  let identityIneligible = false;
  if (readIdentity && bill.paid && bill.state === 'paid') {
    const initial = await store.transact(async tx => membershipPayment(await tx.get(paymentPath(org, id)), org, id));
    if (initial.paymentStatus === 'cleared') return membershipPaymentView(initial);
    // Auth verification stays outside retryable Firestore transactions.
    const identity = await readIdentity(String(initial.memberId));
    identityIneligible = !identity.exists || identity.disabled || !identity.emailVerified;
  }
  return store.transact(async tx => {
    const p = membershipPayment(await tx.get(paymentPath(org, id)), org, id);
    if (p.billId !== bill.id || p.collectionId !== bill.collection_id || p.amountMinor !== bill.amount || !matchesMembershipReference(bill, p.provider, org, id)) throw unavailable();
    if (p.paymentStatus === 'cleared') return membershipPaymentView(p);
    const now = clock();
    if (!bill.paid || bill.state !== 'paid') {
      const status = bill.state === 'deleted' ? 'failed' : now >= Number(p.checkoutExpiresAtMillis) ? 'expired' : 'awaiting_payment';
      const next = { ...p, fulfilmentStatus: status, updatedAtMillis: now };
      tx.set(paymentPath(org, id), next); return membershipPaymentView(next);
    }
    if (bill.paid_amount !== p.amountMinor) throw unavailable();
    const a = await tx.get(accountPath(org, String(p.memberId)));
    const current = membershipAccountAt(a, now);
    const billingPath = membershipBillingPath(org, String(p.memberId));
    const billingState = await tx.get(billingPath);
    // Re-check current organization authority. Paid but ineligible/late => review, never discard money.
    let reason = p.recurringCycleId === undefined && now >= Number(p.checkoutExpiresAtMillis) ? 'checkout_expired' : '';
    if (!isSupportedPaidPlan(p.planId) || p.durationDays !== 30) reason = 'unsupported_plan';
    if (identityIneligible) reason = 'account_ineligible';
    try { await member(tx, org, String(p.memberId), undefined, false); } catch { reason = 'account_ineligible'; }
    const immediate = p.upgradeMode === 'immediate';
    const nextTerm = p.upgradeMode === 'next_term';
    const legacyUpgrade = p.upgradeMode === undefined && p.upgradeExpiresAtMillis !== undefined;
    if (futureUpgrade(a, now) || (p.recurringCycleId !== undefined && current?.planId !== p.planId)) reason = 'plan_changed';
    if (p.billingId !== undefined && (p.billingDueAtMillis !== current?.expiresAtMillis || p.planId !== current?.planId)) reason = 'billing_term_changed';
    if (immediate || nextTerm || legacyUpgrade) {
      const priorExpiry = legacyUpgrade ? p.upgradeExpiresAtMillis : p.basicExpiresAtMillis;
      const priorPaymentId = legacyUpgrade ? p.upgradeFromTransactionId : p.sourceTransactionId;
      if (current?.planId !== 'basic' || current.lastTransactionId !== priorPaymentId || current.expiresAtMillis !== priorExpiry
          || current.organizationId !== org || current.memberId !== p.memberId || p.planId !== 'premium'
          || (legacyUpgrade && Number(priorExpiry) <= now)) reason ||= 'plan_changed';
      if (!reason && current && !await readMembershipTermReceipt(tx, org, String(p.memberId), current, now)) reason = 'source_payment_unavailable';
    } else if (Number(current?.expiresAtMillis ?? 0) > now && current?.planId !== p.planId) {
      reason = 'plan_changed';
    }
    const cycleStart = Math.max(now, Number(current?.expiresAtMillis ?? 0));
    const expiresAtMillis = legacyUpgrade ? Number(p.upgradeExpiresAtMillis) : cycleStart + Number(p.durationDays) * DAY;
    if (!Number.isSafeInteger(expiresAtMillis) || expiresAtMillis > 8640000000000000) reason ||= 'invalid_expiry';
    const startsAtMillis = immediate ? now : cycleStart;
    const scheduled = nextTerm && startsAtMillis > now;
    const next = { ...p, paymentStatus: 'cleared', clearedAtMillis: now, invoiceStatus: 'paid', fulfilmentStatus: reason ? 'reconciliation_required' : 'confirmed', updatedAtMillis: now,
      ...(reason ? { resolutionReason: reason } : { ...(current?.lastTransactionId ? { previousMembershipTerm: { lastTransactionId: current.lastTransactionId, planId: current.planId, planName: current.planName, benefits: current.benefits, expiresAtMillis: current.expiresAtMillis } } : {}), expiresAtMillis, ...((immediate || nextTerm) ? { startsAtMillis } : {}) }) };
    const applyVoucherTerm = !reason && !legacyUpgrade ? await preparePremiumCoachVoucherTerm(tx, org, next, current) : () => undefined;
    if (!reason) {
      const paidBill = paidMembershipBill(billingState, p.planId, current?.expiresAtMillis, id);
      if (paidBill) tx.set(billingPath, paidBill);
      const term = { planId: p.planId, planName: p.planName, benefits: p.benefits, expiresAtMillis, lastTransactionId: id };
      tx.set(accountPath(org, String(p.memberId)), { ...a, organizationId: org, memberId: p.memberId,
        ...(scheduled ? { scheduledUpgrade: { ...term, startsAtMillis } } : { ...term, scheduledUpgrade: null }),
        pendingTransactionId: a?.pendingTransactionId === id ? '' : a?.pendingTransactionId ?? '', autoRenew: false, updatedAtMillis: now });
    }
    tx.set(paymentPath(org, id), next);
    event(tx, org, id, reason ? 'payment_review_required' : scheduled ? 'membership_scheduled' : 'membership_activated', now);
    applyVoucherTerm();
    return membershipPaymentView(next);
  });
}
export async function readMembershipPayment(store: DocumentStore, auth: Auth, raw: unknown, gateway: Pick<BillplzGateway, 'get'>, clock = Date.now, readIdentity?: CoachIdentityReader, xendit?: Pick<BillplzGateway, 'get'>) {
  const { d, org, uid } = context(auth, raw, ['transactionId']);
  const id = requiredIdentifier(d.transactionId, 'transactionId');
  const captured = await store.transact(async tx => {
    await member(tx, org, uid, auth); const p = membershipPayment(await tx.get(paymentPath(org, id)), org, id);
    if (p.memberId !== uid) throw new DomainError('permission-denied', 'Own membership payment required.');
    const now = clock(), check = p.paymentStatus !== 'cleared' && typeof p.billId === 'string' && now - Number(p.lastProviderCheckAtMillis ?? 0) >= 10000;
    let next = p;
    if (p.fulfilmentStatus === 'creating' && now - Number(p.createdAtMillis) >= 120000) next = { ...p, fulfilmentStatus: 'reconciliation_required', resolutionReason: 'bill_creation_uncertain' };
    if (check) next = { ...next, lastProviderCheckAtMillis: now };
    if (next !== p) tx.set(paymentPath(org, id), next);
    return { p: next, check };
  });
  if (captured.check) {
    const provider = captured.p.provider === 'xendit' ? xendit : gateway;
    if (!provider) throw unavailable();
    await settleMembershipPayment(store, org, id, await provider.get(String(captured.p.billId)), clock, readIdentity);
  }
  return store.transact(async tx => { await member(tx, org, uid, auth); return membershipPaymentView(membershipPayment(await tx.get(paymentPath(org, id)), org, id)); });
}
export async function cancelMembershipPayment(
  store: DocumentStore,
  auth: Auth,
  raw: unknown,
  gateway: Pick<BillplzGateway, 'get'> & { expire?: (id: string) => Promise<SandboxBill | null> },
  clock = Date.now,
  readIdentity?: CoachIdentityReader,
  xendit?: Pick<BillplzGateway, 'get'> & { expire?: (id: string) => Promise<SandboxBill | null> },
) {
  const { d, org, uid } = context(auth, raw, ['transactionId', 'action']);
  if (d.action !== 'cancel') throw new DomainError('invalid-argument', 'Unsupported payment action.');
  const id = requiredIdentifier(d.transactionId, 'transactionId');
  const captured = await store.transact(async tx => {
    await member(tx, org, uid, auth);
    const p = membershipPayment(await tx.get(paymentPath(org, id)), org, id);
    if (p.memberId !== uid) throw new DomainError('permission-denied', 'Own membership payment required.');
    const terminal = p.paymentStatus === 'cleared' ||
      ['confirmed', 'expired', 'failed', 'reconciliation_required'].includes(String(p.fulfilmentStatus));
    return { p, check: !terminal && typeof p.billId === 'string', terminal };
  });
  if (captured.terminal) return membershipPaymentView(captured.p);
  if (captured.check) {
    const provider = captured.p.provider === 'xendit' ? xendit : gateway;
    if (!provider) throw unavailable();
    const bill = await provider.get(String(captured.p.billId));
    if (bill.paid && bill.state === 'paid') {
      return settleMembershipPayment(store, org, id, bill, clock, readIdentity);
    }
    if (provider.expire) {
      await provider.expire(String(captured.p.billId));
    }
  }
  return store.transact(async tx => {
    await member(tx, org, uid, auth);
    const p = membershipPayment(await tx.get(paymentPath(org, id)), org, id);
    if (p.memberId !== uid) throw new DomainError('permission-denied', 'Own membership payment required.');
    if (p.paymentStatus === 'cleared' ||
        ['confirmed', 'expired', 'failed', 'reconciliation_required'].includes(String(p.fulfilmentStatus))) {
      return membershipPaymentView(p);
    }
    const a = await tx.get(accountPath(org, uid));
    const now = clock();
    const next = { ...p, fulfilmentStatus: 'expired', resolutionReason: 'member_cancelled', updatedAtMillis: now };
    tx.set(paymentPath(org, id), next);
    if (a && a.pendingTransactionId === id) {
      tx.set(accountPath(org, uid), { ...a, pendingTransactionId: '', updatedAtMillis: now });
    }
    event(tx, org, id, 'checkout_cancelled', now, { actorId: uid });
    return membershipPaymentView(next);
  });
}
export async function membershipRefund(store: DocumentStore, auth: Auth, raw: unknown, clock = Date.now) {
  const { d, org, uid } = context(auth, raw, ['transactionId', 'reason', 'notes']);
  const id = requiredIdentifier(d.transactionId, 'transactionId');
  if (typeof d.reason !== 'string' || d.reason.trim().length < 5 || d.reason.length > 200 || typeof d.notes !== 'string' || d.notes.length > 2000) throw new DomainError('invalid-argument', 'Enter a refund reason and notes.');
  const reason = d.reason.trim(), notes = d.notes.trim();
  return store.transact(async tx => {
    await member(tx, org, uid, auth); const p = membershipPayment(await tx.get(paymentPath(org, id)), org, id), now = clock();
    if (p.memberId !== uid) throw new DomainError('permission-denied', 'Own membership payment required.');
    if (p.paymentStatus !== 'cleared' || !Number.isSafeInteger(p.clearedAtMillis) || now < Number(p.clearedAtMillis) || now - Number(p.clearedAtMillis) > 7 * DAY) throw new DomainError('failed-precondition', 'Refund requests require a cleared payment within seven days.');
    if (p.refundStatus) return membershipPaymentView(p);
    const next = { ...p, refundStatus: 'pending_review', invoiceStatus: 'disputed', refundReason: reason, refundNotes: notes, refundRequestedAtMillis: now, fulfilmentStatus: 'reconciliation_required', resolutionReason: 'member_refund_requested', updatedAtMillis: now };
    tx.set(paymentPath(org, id), next); event(tx, org, id, 'refund_requested', now, { actorId: uid });
    return membershipPaymentView(next);
  });
}

export async function membershipOverview(store: DocumentStore, auth: Auth, raw: unknown, reader: {
  plans(org: string): Promise<{ id: string; data: DocumentData }[]>;
  payments(org: string, uid: string): Promise<{ id: string; data: DocumentData }[]>;
}, clock = Date.now, readIdentity?: CoachIdentityReader) {
  const { org, uid } = context(auth, raw, []);
  // Independent authorization sources may overlap; neither catalogue nor
  // history is queried until both have succeeded. No cross-request cache.
  const [, identity] = await Promise.all([
    store.transact(tx => member(tx, org, uid, auth)),
    readIdentity?.(uid),
  ]);
  if (readIdentity && (!identity || !identity.exists || identity.disabled || !identity.emailVerified)) {
    throw new DomainError('permission-denied', 'Current verified Member access is required.');
  }
  const [plans, payments] = await Promise.all([reader.plans(org), reader.payments(org, uid)]);
  return store.transact(async tx => {
    const now = clock(), { account: a, entitlement } = await readMembershipEntitlement(tx, auth, org, now);
    const scheduled = futureUpgrade(a, now);
    const billing = await materializeMembershipBill(tx, org, uid, now);
    return { schemaVersion: 1, organizationId: org, memberId: uid, serverNowMillis: now, billingSupported: true, billing: membershipBillingView(billing, now),
      entitlement,
      ...(scheduled ? { scheduledUpgrade: { planId: scheduled.planId, planName: scheduled.planName,
        startsAtMillis: scheduled.startsAtMillis, expiresAtMillis: scheduled.expiresAtMillis } } : {}),
      account: a ? { planId: a.planId ?? '', planName: a.planName ?? '', benefits: a.benefits ?? [], expiresAtMillis: a.expiresAtMillis ?? 0, status: Number(a.expiresAtMillis ?? 0) > now ? 'active' : 'expired' } : { status: 'none' },
      plans: plans.filter(r => r.data.active === true && isSupportedPaidPlan(r.id)).map(r => membershipPlan(r.id, r.data)),
      transactions: payments.filter(r => ['MembershipPurchase', 'MembershipRenewal'].includes(String(r.data.kind)) && r.data.memberId === uid).map(r => membershipPaymentView(membershipPayment(r.data, org, r.id))).sort((a, b) => Number(b.createdAtMillis) - Number(a.createdAtMillis)) };
  });
}
