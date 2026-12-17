import { DomainError } from '../../platform/errors';
import type { DocumentData, DocumentStore } from '../../platform/firestore/store';
import { keyOf } from '../../platform/idempotency';
import { InputValidationError } from '../../platform/validation';
import { coachAuthority, commandContext, expectedRevision, receipt, replayReceipt, saveReceipt, type CoachAuth } from './coach-management-common';
const preferenceKeys = ['newBookings', 'cancellations', 'reminders'];
const defaults = { newBookings: true, cancellations: true, reminders: false };

async function refreshCoachReadScope(store: DocumentStore, auth: CoachAuth, raw: unknown) {
  const { uid, org } = commandContext(auth, raw, ['schemaVersion', 'organizationId', 'action']);
  const root = `orgs/${org}`;
  const scopePath = `${root}/coachReadScopes/${uid}`;
  const denied = () => new DomainError('permission-denied', 'Account is not authorized.');
  return store.transact(async tx => {
    await coachAuthority(tx, org, uid, ['coach', 'admin']);
    const [user, member, existing] = await Promise.all([
      tx.get(`users/${uid}`), tx.get(`${root}/members/${uid}`), tx.get(scopePath),
    ]);
    const lifecycle = user?.accountLifecycle as DocumentData | undefined;
    const authTime = auth!.token.auth_time;
    if (lifecycle !== undefined && (!lifecycle || lifecycle.schemaVersion !== 1 || lifecycle.state !== 'active'
      || lifecycle.revocationPending !== false || typeof lifecycle.revision !== 'number'
      || !Number.isSafeInteger(lifecycle.revision) || lifecycle.revision < 1
      || typeof lifecycle.requestedAtMillis !== 'number' || !Number.isSafeInteger(lifecycle.requestedAtMillis) || lifecycle.requestedAtMillis <= 0
      || lifecycle.sessionNotBeforeSeconds !== Math.floor(lifecycle.requestedAtMillis / 1000) + 1
      || typeof authTime !== 'number' || !Number.isSafeInteger(authTime) || authTime < lifecycle.sessionNotBeforeSeconds)) {
      throw denied();
    }
    const ids: unknown = member?.branchIds;
    if (!Array.isArray(ids) || ids.length > 8 || new Set(ids).size !== ids.length
      || ids.some(id => typeof id !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(id))) throw denied();
    const branches = await Promise.all(ids.map(id => tx.get(`${root}/branches/${id}`)));
    if (branches.some(branch => branch?.status !== 'active'
      || (branch.organizationId !== undefined && branch.organizationId !== org))) throw denied();
    const validated: unknown = existing?.validatedBranchIds;
    if (existing?.schemaVersion !== 1 || existing.organizationId !== org || existing.userId !== uid
      || existing.role !== member!.role || !Array.isArray(validated) || validated.length !== ids.length
      || ids.some((id, index) => id !== validated[index])) {
      tx.set(scopePath, { schemaVersion: 1, organizationId: org, userId: uid, role: member!.role, validatedBranchIds: ids });
    }
    return { schemaVersion: 1 };
  });
}

export async function getCoachAccountSettings(store: DocumentStore, auth: CoachAuth, raw: unknown) {
  const { uid, org } = commandContext(auth, raw, ['schemaVersion', 'organizationId']);
  return store.transact(async tx => { await coachAuthority(tx, org, uid, ['coach']); const user = (await tx.get(`users/${uid}`))!; return { schemaVersion: 1, revision: user.coachAccountRevision ?? 0, updatedAtMillis: user.coachAccountUpdatedAtMillis ?? null, contactPhone: user.contactPhone ?? '', coachNotificationPreferences: user.coachNotificationPreferences ?? defaults }; });
}
export async function saveCoachAccountSettings(store: DocumentStore, auth: CoachAuth, raw: unknown, clock = Date.now): Promise<DocumentData> {
  if (raw && typeof raw === 'object' && 'action' in raw && raw.action === 'refreshReadScope') {
    return refreshCoachReadScope(store, auth, raw);
  }
  const { uid, org, data } = commandContext(auth, raw, ['schemaVersion', 'organizationId', 'requestId', 'expectedRevision', 'contactPhone', 'coachNotificationPreferences']);
  const expected = expectedRevision(data.expectedRevision);
  if (typeof data.contactPhone !== 'string') throw new InputValidationError('Phone must be E.164.');
  const phone = data.contactPhone.trim().replace(/[ ()-]/g, '');
  if (phone !== '' && !/^\+[1-9]\d{7,14}$/.test(phone)) throw new InputValidationError('Phone must be E.164.');
  const prefs = data.coachNotificationPreferences as Record<string, unknown>;
  if (!prefs || typeof prefs !== 'object' || Object.keys(prefs).length !== 3 || preferenceKeys.some(k => typeof prefs[k] !== 'boolean')) throw new InputValidationError('Invalid notification preferences.');
  const preferences = Object.fromEntries(preferenceKeys.map(k => [k, prefs[k]]));
  const fingerprint = keyOf(org, expected, phone, preferences), receiptPath = receipt(org, uid, 'saveCoachAccountSettings', data.requestId);
  return store.transact(async tx => {
    await coachAuthority(tx, org, uid, ['coach']);
    const prior = replayReceipt(await tx.get(receiptPath), fingerprint); if (prior) return prior;
    const userPath = `users/${uid}`, user = (await tx.get(userPath))!;
    if ((user.coachAccountRevision ?? 0) !== expected) throw new DomainError('aborted', 'Account settings changed. Reload first.');
    const claimPath = phone ? `phoneClaims/${keyOf(phone)}` : null, claim = claimPath ? await tx.get(claimPath) : undefined;
    const oldPhone = typeof user.contactPhone === 'string' ? user.contactPhone : null;
    const oldClaimPath = oldPhone ? `phoneClaims/${keyOf(oldPhone)}` : null;
    const oldClaim = oldClaimPath && oldClaimPath !== claimPath ? await tx.get(oldClaimPath) : null;
    if (claim && claim.uid !== uid && claim.active !== false) throw new DomainError('already-exists', 'Phone is already in use.');
    const now = clock(), revision = expected + 1;
    if (claimPath) tx.set(claimPath, { uid, organizationId: org, active: true, updatedAtMillis: now });
    if (oldClaimPath && oldClaimPath !== claimPath && oldClaim?.uid === uid) tx.set(oldClaimPath, { ...oldClaim, active: false, updatedAtMillis: now });
    tx.set(userPath, { ...user, contactPhone: phone, coachNotificationPreferences: preferences, coachAccountRevision: revision, coachAccountUpdatedAtMillis: now });
    const result = { schemaVersion: 1, revision, updatedAtMillis: now, contactPhone: phone, coachNotificationPreferences: preferences };
    saveReceipt(tx, receiptPath, uid, fingerprint, result, now); return result;
  });
}
