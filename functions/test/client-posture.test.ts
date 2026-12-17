import { describe, expect, it } from 'vitest';
import { MemoryStore } from './memory-store';
import { getClientPostureHistory } from '../src/modules/coaching/client-posture-service';
import { WORKOUT_CONSENT_VERSION } from '../src/modules/workouts/workout-validation';
import { digestOf } from '../src/modules/workouts/workout-backup-validation';
import { payload as backupPayload } from './workout-backup-fixture';

describe('client posture history service', () => {
  const org = 'org-1';
  const coachUid = 'coach-1';
  const memberUid = 'member-1';

  function setupStore() {
    const store = new MemoryStore();
    store.documents.set(`users/${memberUid}`, { schemaVersion: 1, organizationId: org });
    store.documents.set(`orgs/${org}/members/${memberUid}`, { schemaVersion: 1, organizationId: org, role: 'member', status: 'active', branchIds: ['branch-1'] });
    store.documents.set(`orgs/${org}`, { schemaVersion: 1, status: 'active' });
    store.documents.set(`orgs/${org}/branches/branch-1`, { schemaVersion: 1, status: 'active' });
    store.documents.set(`users/${coachUid}`, { schemaVersion: 1, organizationId: org });
    store.documents.set(`orgs/${org}/members/${coachUid}`, {
      schemaVersion: 1,
      organizationId: org,
      role: 'coach',
      status: 'active',
      branchIds: ['branch-1'],
    });
    store.documents.set(`orgs/${org}/bookings/booking-1`, {
      schemaVersion: 1,
      organizationId: org,
      coachId: coachUid,
      branchId: 'branch-1',
      memberId: memberUid,
      status: 'confirmed',
    });
    return store;
  }

  const coachAuth = { uid: coachUid, token: { email_verified: true } };

  const request = { schemaVersion: 1, organizationId: org, memberId: memberUid, bookingId: 'booking-1' };
  const sharingPath = `orgs/${org}/coachSharing/${memberUid}`;

  function allowSharing(store: MemoryStore) {
    store.documents.set(`orgs/${org}/workoutConsents/${memberUid}`, {
      schemaVersion: 1, consentVersion: WORKOUT_CONSENT_VERSION, revokedAtMillis: null,
    });
    store.documents.set(sharingPath, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
  }

  function backup(id: string, changes = {}) {
    const payload = { ...backupPayload, sessionId: id, organizationId: org, userId: memberUid, ...changes };
    return {
      schemaVersion: 1, kind: 'session', id, key: `session-${id}`,
      classification: 'provisional_member_backup', payloadJson: JSON.stringify(payload), digest: digestOf(payload),
    };
  }

  it('includes eligible backup scores, keeps the accepted copy and ignores invalid or unscored backups', async () => {
    const store = setupStore();
    allowSharing(store);
    const end = Date.parse(backupPayload.endedAt);
    const result = await getClientPostureHistory(store, coachAuth, request, {
      readMemberSessions: async () => [
        { sessionId: 'dupe', exerciseId: 'squat', endedAtMillis: end - 1000, formScorePercent: 75, status: 'accepted' },
        { sessionId: 'invalid/path', exerciseId: 'squat', endedAtMillis: end, formScorePercent: 75, status: 'accepted' },
        { sessionId: 'invalid-date', exerciseId: 'squat', endedAtMillis: 8640000000000000, formScorePercent: 75, status: 'accepted' },
      ],
      readMemberBackups: async (organizationId: string, memberId: string) => {
        expect([organizationId, memberId]).toEqual([org, memberUid]);
        return [
          backup('dupe'), backup('saved'),
          backup('foreign', { userId: 'other' }),
          backup('fictional', { provenance: 'recordedFixture' }),
          { ...backup('corrupt'), digest: 'wrong' },
          backup('unscored', { accuracy: 0, poseMetrics: { ...backupPayload.poseMetrics, formScorePercent: null } }),
        ];
      },
    });
    expect(result.message).toContain('cloud backups');
    expect(result.sessions).toEqual([
      { sessionId: 'saved', exerciseId: 'squat', completedAtMillis: end, overallScore: 90 },
      { sessionId: 'dupe', exerciseId: 'squat', completedAtMillis: end - 1000, overallScore: 75 },
    ]);
  });

  it('does not return backup scores if sharing is revoked during the read', async () => {
    const store = setupStore();
    allowSharing(store);
    const result = await getClientPostureHistory(store, coachAuth, request, {
      readMemberSessions: async () => [],
      readMemberBackups: async () => {
        await store.transact(async tx => {
          const current = await tx.get(sharingPath);
          tx.set(sharingPath, { ...current, enabled: false });
        });
        return [backup('saved')];
      },
    });
    expect(result).toMatchObject({ authorized: false, sessions: [] });
  });

  it('does not read backups unless the assigned coach has current sharing permission', async () => {
    const result = await getClientPostureHistory(setupStore(), coachAuth, request, {
      readMemberSessions: async () => [],
      readMemberBackups: async () => { throw new Error('must not read backups'); },
    });
    expect(result).toMatchObject({ authorized: false, sessions: [] });
  });

  it('reports a bounded search when newer unscored uploads can hide older scores', async () => {
    const store = setupStore();
    allowSharing(store);
    const result = await getClientPostureHistory(store, coachAuth, request, {
      readMemberSessions: async () => [],
      readMemberBackups: async (_org, _memberId, limit) => Array.from({ length: limit }, (_, i) =>
        backup(`unscored-${i}`, { accuracy: 0, poseMetrics: { ...backupPayload.poseMetrics, formScorePercent: null } })),
    });
    expect(result).toMatchObject({ authorized: true, measurementsStatus: 'history_scan_limited', sessions: [] });
  });

  it('rejects caller without verified email', async () => {
    const store = setupStore();
    await expect(
      getClientPostureHistory(store, { uid: coachUid, token: { email_verified: false } }, {
        schemaVersion: 1,
        organizationId: org,
        memberId: memberUid,
        bookingId: 'booking-1',
      })
    ).rejects.toThrow('Verify the account email before continuing.');
  });

  it('rejects caller who is not an active coach in organization', async () => {
    const store = new MemoryStore();
    store.documents.set(`orgs/${org}`, { schemaVersion: 1, status: 'active' });
    store.documents.set(`users/${coachUid}`, { schemaVersion: 1, organizationId: org });
    store.documents.set(`orgs/${org}/members/${coachUid}`, {
      schemaVersion: 1,
      organizationId: org,
      role: 'member',
      status: 'active',
      branchIds: ['branch-1'],
    });

    await expect(
      getClientPostureHistory(store, coachAuth, {
        schemaVersion: 1,
        organizationId: org,
        memberId: memberUid,
        bookingId: 'booking-1',
      })
    ).rejects.toThrow('Only coaches may query client posture history.');
  });

  it('returns unauthorized_relationship when bookingId is missing or unverified', async () => {
    const store = setupStore();
    if (store.documents.get(`orgs/${org}/workoutConsents/${memberUid}`)?.shareWithAssignedCoach === true) {
      store.documents.set(`orgs/${org}/coachSharing/${memberUid}`, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
    }
    const result = await getClientPostureHistory(store, coachAuth, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
    });

    expect(result.authorized).toBe(false);
    expect(result.sharingStatus).toBe('unauthorized_relationship');
    expect(result.sessions).toEqual([]);
  });

  it('returns unauthorized_relationship when booking belongs to a different coach', async () => {
    const store = setupStore();
    store.documents.set(`orgs/${org}/bookings/booking-other`, {
      schemaVersion: 1,
      organizationId: org,
      coachId: 'coach-2',
      memberId: memberUid,
      status: 'confirmed',
    });

    if (store.documents.get(`orgs/${org}/workoutConsents/${memberUid}`)?.shareWithAssignedCoach === true) {
      store.documents.set(`orgs/${org}/coachSharing/${memberUid}`, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
    }
    const result = await getClientPostureHistory(store, coachAuth, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      bookingId: 'booking-other',
    });

    expect(result.authorized).toBe(false);
    expect(result.sharingStatus).toBe('unauthorized_relationship');
    expect(result.sessions).toEqual([]);
  });

  it('returns consent_not_granted when relationship is verified but member has no consent record', async () => {
    const store = setupStore();
    if (store.documents.get(`orgs/${org}/workoutConsents/${memberUid}`)?.shareWithAssignedCoach === true) {
      store.documents.set(`orgs/${org}/coachSharing/${memberUid}`, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
    }
    const result = await getClientPostureHistory(store, coachAuth, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      bookingId: 'booking-1',
    });

    expect(result.authorized).toBe(false);
    expect(result.sharingStatus).toBe('consent_not_granted');
    expect(result.sessions).toEqual([]);
  });

  it('returns consent_revoked when member consent was revoked', async () => {
    const store = setupStore();
    store.documents.set(`orgs/${org}/workoutConsents/${memberUid}`, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      consentVersion: WORKOUT_CONSENT_VERSION,
      acknowledgementId: 'ack-1',
      acknowledgedAtMillis: 1000,
      revokedAtMillis: 2000,
    });

    if (store.documents.get(`orgs/${org}/workoutConsents/${memberUid}`)?.shareWithAssignedCoach === true) {
      store.documents.set(`orgs/${org}/coachSharing/${memberUid}`, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
    }
    const result = await getClientPostureHistory(store, coachAuth, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      bookingId: 'booking-1',
    });

    expect(result.authorized).toBe(false);
    expect(result.sharingStatus).toBe('consent_revoked');
    expect(result.sessions).toEqual([]);
  });

  it('returns granted with measurements_pending_validation when active consent exists', async () => {
    const store = setupStore();
    store.documents.set(`orgs/${org}/workoutConsents/${memberUid}`, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      consentVersion: WORKOUT_CONSENT_VERSION,
      acknowledgementId: 'ack-1',
      acknowledgedAtMillis: 1000,
      revokedAtMillis: null,
      shareWithAssignedCoach: true,
    });

    if (store.documents.get(`orgs/${org}/workoutConsents/${memberUid}`)?.shareWithAssignedCoach === true) {
      store.documents.set(`orgs/${org}/coachSharing/${memberUid}`, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
    }
    const result = await getClientPostureHistory(store, coachAuth, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      bookingId: 'booking-1',
    });

    expect(result.authorized).toBe(true);
    expect(result.sharingStatus).toBe('granted');
    expect(result.measurementsStatus).toBe('measurements_pending_validation');
    expect(result.sessions).toEqual([]);
  });

  it('returns consent_not_granted when member restricted coach sharing', async () => {
    const store = setupStore();
    store.documents.set(`orgs/${org}/workoutConsents/${memberUid}`, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      consentVersion: WORKOUT_CONSENT_VERSION,
      acknowledgementId: 'ack-1',
      acknowledgedAtMillis: 1000,
      revokedAtMillis: null,
      shareWithAssignedCoach: false,
    });

    if (store.documents.get(`orgs/${org}/workoutConsents/${memberUid}`)?.shareWithAssignedCoach === true) {
      store.documents.set(`orgs/${org}/coachSharing/${memberUid}`, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
    }
    const result = await getClientPostureHistory(store, coachAuth, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      bookingId: 'booking-1',
    });

    expect(result.authorized).toBe(false);
    expect(result.sharingStatus).toBe('consent_not_granted');
    expect(result.message).toContain('restricted workout sharing');
    expect(result.sessions).toEqual([]);
  });

  it('does not query private sessions after Coach reassignment', async () => {
    const store = setupStore();
    store.documents.set(`orgs/${org}/members/${coachUid}`, { schemaVersion: 1, organizationId: org, role: 'coach', status: 'active', branchIds: ['branch-2'] });
    const result = await getClientPostureHistory(store, coachAuth, { schemaVersion: 1, organizationId: org, memberId: memberUid, bookingId: 'booking-1' }, { readMemberSessions: async () => { throw new Error('must not read private sessions'); } });
    expect(result.authorized).toBe(false);
  });
  it('denies missing coach-sharing permission without reading workouts', async () => {
    const store = setupStore();
    store.documents.set(`orgs/${org}/workoutConsents/${memberUid}`, {
      schemaVersion: 1, consentVersion: WORKOUT_CONSENT_VERSION, revokedAtMillis: null,
    });
    if (store.documents.get(`orgs/${org}/workoutConsents/${memberUid}`)?.shareWithAssignedCoach === true) {
      store.documents.set(`orgs/${org}/coachSharing/${memberUid}`, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
    }
    const result = await getClientPostureHistory(store, coachAuth, {
      schemaVersion: 1, organizationId: org, memberId: memberUid, bookingId: 'booking-1',
    }, { readMemberSessions: async () => { throw new Error('Private workouts must not be queried'); } });
    expect(result.authorized).toBe(false);
  });
  it('returns available measurements and real sessions when reader returns accepted workouts', async () => {
    const store = setupStore();
    store.documents.set(`orgs/${org}/workoutConsents/${memberUid}`, {
      schemaVersion: 1,
      organizationId: org,
      memberId: memberUid,
      consentVersion: WORKOUT_CONSENT_VERSION,
      acknowledgementId: 'ack-1',
      acknowledgedAtMillis: 1000,
      revokedAtMillis: null,
      shareWithAssignedCoach: true,
    });

    const mockReader = {
      readMemberSessions: async () => [
        { sessionId: 'unscored', exerciseId: 'bodyweight_squat', endedAtMillis: 1729000000, formScorePercent: null },
        {
          sessionId: 'session-1',
          exerciseId: 'bodyweight_squat',
          endedAtMillis: 1729000000,
          formScorePercent: 88.5,
          status: 'accepted',
        },
        {
          sessionId: 'session-2',
          exerciseId: 'romanian_deadlift',
          endedAtMillis: 1729100000,
          formScorePercent: 92.0,
          status: 'accepted',
        },
      ],
    };

    if (store.documents.get(`orgs/${org}/workoutConsents/${memberUid}`)?.shareWithAssignedCoach === true) {
      store.documents.set(`orgs/${org}/coachSharing/${memberUid}`, { schemaVersion: 1, organizationId: org, memberId: memberUid, enabled: true });
    }
    const result = await getClientPostureHistory(
      store,
      coachAuth,
      {
        schemaVersion: 1,
        organizationId: org,
        memberId: memberUid,
        bookingId: 'booking-1',
      },
      mockReader
    );

    expect(result.authorized).toBe(true);
    expect(result.sharingStatus).toBe('granted');
    expect(result.measurementsStatus).toBe('available');
    expect(result.sessions).toEqual([
      {
        sessionId: 'session-2',
        exerciseId: 'romanian_deadlift',
        completedAtMillis: 1729100000,
        overallScore: 92,
      },
      {
        sessionId: 'session-1',
        exerciseId: 'bodyweight_squat',
        completedAtMillis: 1729000000,
        overallScore: 89,
      },
    ]);
  });
});
