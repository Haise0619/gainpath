import type { DocumentData, DocumentStore } from '../../platform/firestore/store';
import { requireVerifiedEmail } from '../../platform/auth-context';
import { DomainError } from '../../platform/errors';
import { InputValidationError, requiredIdentifier } from '../../platform/validation';
import { allowed, MAX_TIME, object } from './coach-availability-contracts';
import { currentBookingMembership, requireBookingOrganization } from './booking-validation';
import { WORKOUT_CONSENT_VERSION } from '../workouts/workout-validation';
import { digestOf, validateBackupPayload } from '../workouts/workout-backup-validation';

const HISTORY_SCAN_LIMIT = 100;

export interface ClientPostureSessionRecord {
  sessionId: string;
  exerciseId: string;
  completedAtMillis: number;
  overallScore: number;
}

export interface WorkoutSessionQueryReader {
  readMemberSessions(org: string, memberId: string, limit?: number): Promise<Record<string, unknown>[]>;
  readMemberBackups?(org: string, memberId: string, limit: number): Promise<DocumentData[]>;
}

export interface ClientPostureResult {
  schemaVersion: 1;
  memberId: string;
  authorized: boolean;
  sharingStatus: 'granted' | 'consent_not_granted' | 'consent_revoked' | 'unauthorized_relationship';
  measurementsStatus: 'available' | 'measurements_pending_validation' | 'history_scan_limited';
  message: string;
  sessions: ClientPostureSessionRecord[];
}

export async function getClientPostureHistory(
  store: DocumentStore,
  auth: { uid: string; token: Record<string, unknown> } | undefined,
  raw: unknown,
  sessionReader?: WorkoutSessionQueryReader
): Promise<ClientPostureResult> {
  requireVerifiedEmail(auth);
  const input = object(raw);
  allowed(input, ['schemaVersion', 'organizationId', 'memberId', 'bookingId']);
  if (input.schemaVersion !== 1) throw new InputValidationError('schemaVersion 1 is required.');
  const org = requiredIdentifier(input.organizationId, 'organizationId');
  const memberId = requiredIdentifier(input.memberId, 'memberId');
  const coachUid = requiredIdentifier(auth!.uid, 'actorId');
  const bookingId = typeof input.bookingId === 'string' && input.bookingId.trim() ? input.bookingId.trim() : undefined;

  const checkAccess = () => store.transact<ClientPostureResult | null>(async tx => {
    const coachActor = await currentBookingMembership(tx, org, coachUid);
    await requireBookingOrganization(tx, org);

    if (coachActor.role !== 'coach') {
      throw new DomainError('permission-denied', 'Only coaches may query client posture history.');
    }

    if (coachActor.branchIds.length === 0) {
      throw new DomainError('permission-denied', 'Active coach branch assignment is required.');
    }

    // Verify coach-client booking relationship before accessing client workout consent/data
    if (!bookingId) {
      return {
        schemaVersion: 1,
        memberId,
        authorized: false,
        sharingStatus: 'unauthorized_relationship',
        measurementsStatus: 'measurements_pending_validation',
        message: 'A confirmed booking reference is required to verify the coaching relationship.',
        sessions: [],
      };
    }

    const bookingDoc = await tx.get(`orgs/${org}/bookings/${bookingId}`);
    if (
      !bookingDoc ||
      bookingDoc.schemaVersion !== 1 ||
      bookingDoc.organizationId !== org ||
      bookingDoc.coachId !== coachUid ||
      bookingDoc.memberId !== memberId ||
      !coachActor.branchIds.includes(String(bookingDoc.branchId)) ||
      (bookingDoc.status !== 'confirmed' && bookingDoc.status !== 'completed')
    ) {
      return {
        schemaVersion: 1,
        memberId,
        authorized: false,
        sharingStatus: 'unauthorized_relationship',
        measurementsStatus: 'measurements_pending_validation',
        message: 'No active or completed booking relationship found for this member and session.',
        sessions: [],
      };
    }

    const branch = await tx.get(`orgs/${org}/branches/${String(bookingDoc.branchId)}`);
    const target = await currentBookingMembership(tx, org, memberId);
    if (branch?.status !== 'active' || target.role !== 'member' || !target.branchIds.includes(String(bookingDoc.branchId))) throw new DomainError('permission-denied', 'Current coaching relationship is unavailable.');
    const consentDoc = await tx.get(`orgs/${org}/workoutConsents/${memberId}`);
    if (!consentDoc || consentDoc.schemaVersion !== 1 || consentDoc.consentVersion !== WORKOUT_CONSENT_VERSION) {
      return {
        schemaVersion: 1,
        memberId,
        authorized: false,
        sharingStatus: 'consent_not_granted',
        measurementsStatus: 'measurements_pending_validation',
        message: 'The member has not allowed measured workout summaries to be uploaded.',
        sessions: [],
      };
    }

    if (consentDoc.revokedAtMillis !== null) {
      return {
        schemaVersion: 1,
        memberId,
        authorized: false,
        sharingStatus: 'consent_revoked',
        measurementsStatus: 'measurements_pending_validation',
        message: 'Member has revoked workout sharing consent.',
        sessions: [],
      };
    }

    const sharing = await tx.get(`orgs/${org}/coachSharing/${memberId}`);
    if (sharing?.schemaVersion !== 1 || sharing.organizationId !== org || sharing.memberId !== memberId || sharing.enabled !== true) {
      return {
        schemaVersion: 1,
        memberId,
        authorized: false,
        sharingStatus: 'consent_not_granted',
        measurementsStatus: 'measurements_pending_validation',
        message: 'Member has restricted workout sharing with coaches.',
        sessions: [],
      };
    }

    return null;
  });

  const denied = await checkAccess();
  if (denied) return denied;

  const [accepted, backups] = await Promise.all([
    sessionReader?.readMemberSessions(org, memberId, HISTORY_SCAN_LIMIT + 1) ?? [],
    sessionReader?.readMemberBackups?.(org, memberId, HISTORY_SCAN_LIMIT + 1) ?? [],
  ]);
  const accessChanged = await checkAccess();
  if (accessChanged) return accessChanged;

  const scanLimited = accepted.length > HISTORY_SCAN_LIMIT || backups.length > HISTORY_SCAN_LIMIT;
  const history = new Map<string, { record: ClientPostureSessionRecord; fromBackup: boolean }>();
  for (const row of accepted.slice(0, HISTORY_SCAN_LIMIT)) {
    if (row.status !== 'accepted') continue;
    const record = scoredSession(row.sessionId, row.exerciseId, row.endedAtMillis ?? row.acceptedAtMillis, row.formScorePercent);
    if (record) history.set(record.sessionId, { record, fromBackup: false });
  }
  for (const backup of backups.slice(0, HISTORY_SCAN_LIMIT)) {
    const record = backedUpSession(backup, org, memberId);
    if (record && !history.has(record.sessionId)) {
      history.set(record.sessionId, { record, fromBackup: true });
    }
  }
  const recent = [...history.values()]
    .sort((a, b) => b.record.completedAtMillis - a.record.completedAtMillis)
    .slice(0, 20);

  let message = 'Sharing is enabled. No scored workouts are available in the cloud yet.';
  if (recent.length > 0) {
    message = recent.some(entry => entry.fromBackup)
      ? 'Includes estimated form scores from the member’s cloud backups.'
      : 'Estimated form scores from accepted workout sessions.';
    if (scanLimited) message += ' Additional cloud records may exist outside this view.';
  } else if (scanLimited) {
    message = 'Sharing is enabled. No scores were found in the recent cloud records checked. Additional records may exist.';
  }
  return {
    schemaVersion: 1,
    memberId,
    authorized: true,
    sharingStatus: 'granted',
    measurementsStatus: recent.length ? 'available' : scanLimited ? 'history_scan_limited' : 'measurements_pending_validation',
    message,
    sessions: recent.map(entry => entry.record),
  };
}

function scoredSession(sessionId: unknown, exerciseId: unknown, date: unknown, score: unknown): ClientPostureSessionRecord | null {
  const identifier = /^[A-Za-z0-9_-]{1,128}$/;
  if (typeof sessionId !== 'string' || !identifier.test(sessionId) ||
      typeof exerciseId !== 'string' || !identifier.test(exerciseId) ||
      typeof date !== 'number' || !Number.isSafeInteger(date) || date < 1 || date > MAX_TIME ||
      typeof score !== 'number' || !Number.isFinite(score) || score < 0 || score > 100) return null;
  return { sessionId, exerciseId, completedAtMillis: date, overallScore: Math.round(score) };
}

function backedUpSession(backup: DocumentData, org: string, memberId: string): ClientPostureSessionRecord | null {
  const { schemaVersion, classification, kind, id, key, payloadJson, digest } = backup;
  if (schemaVersion !== 1 || classification !== 'provisional_member_backup' || kind !== 'session' ||
      typeof id !== 'string' || key !== `session-${id}` || typeof payloadJson !== 'string') return null;
  try {
    const payload = validateBackupPayload(kind, id, org, memberId, JSON.parse(payloadJson));
    if (digestOf(payload) !== digest) return null;
    const metrics = payload.poseMetrics as DocumentData;
    return scoredSession(id, payload.exerciseId, Date.parse(String(payload.endedAt)), metrics.formScorePercent);
  } catch (error) {
    if (error instanceof SyntaxError || error instanceof InputValidationError) return null;
    throw error;
  }
}
