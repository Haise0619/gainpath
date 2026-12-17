import { readPublishedRoutineCovers } from '../recommendation/published-routine-covers';
import { getStorage } from 'firebase-admin/storage';
import { adminCertificationDocument } from '../coaching/admin-certification-document';
import { adminCoachReviews } from '../coaching/admin-coach-reviews';
import { lookupBranchAddress } from './branch-address-geocoding';
import { adminAccountAccess, adminAccountActions } from './admin-account-access';
import { requireCurrentLifecycleIdentity } from './member-account-lifecycle-callables';
import { getAuth } from 'firebase-admin/auth';
import { provisionCoach } from './coach-provisioning';
import { AggregateField, FieldPath, getFirestore } from 'firebase-admin/firestore';
import { createHash } from 'node:crypto';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { requireVerifiedEmail } from '../../platform/auth-context';
import { requiredIdentifier } from '../../platform/validation';
import { currentBookingMembership, requireBookingOrganization } from '../coaching/booking-validation';
import { FirebaseRewardCoverStore } from '../gamification/reward-cover-storage';
import { FirestoreStore } from '../../platform/firestore/firestore-store';
import { coachCommandError } from '../coaching/coach-profile-callables';
import { branchManagement } from './branch-management';
import { branchOperations, branchOperationsActions } from './branch-operations';
import { readBranchReport } from '../analytics/branch-report';
import { readOperationsCalendar } from '../analytics/operations-calendar';
import { authorizeAdminReport } from '../analytics/admin-reporting';
import { readMemberAnnouncements } from '../content/member-announcements';

export const branchManagementCommand = onCall({ region: 'asia-southeast1', enforceAppCheck: true }, async request => {
  try {
    const db = getFirestore();
    const input = request.data;
    if (input?.action === 'publishedRoutineCovers') {
      requireVerifiedEmail(request.auth);
      const org = requiredIdentifier(input.organizationId, 'organizationId');
      return await new FirestoreStore(db).transact(async tx => {
        await requireBookingOrganization(tx, org);
        await currentBookingMembership(tx, org, request.auth!.uid);
        return readPublishedRoutineCovers(tx, org, {schemaVersion:1,organizationId:org,routineIds:input.routineIds});
      });
    }
    if (input?.action === 'coachCertificationDocument') return await adminCertificationDocument(new FirestoreStore(db), request.auth, input, async (path, generation) => {
      const file = getStorage().bucket().file(path, {generation});
      const [metadata] = await file.getMetadata();
      const size = Number(metadata.size), contentType = metadata.contentType ?? '';
      if (!Number.isSafeInteger(size) || size < 1 || size > 5 * 1024 * 1024) throw new HttpsError('failed-precondition', 'Document exceeds the preview limit or is empty.');
      const [bytes] = await file.download({start:0,end:size-1,validation:false});
      return {bytes,contentType};
    });
    if (input?.action === 'coachMemberReviews') return await adminCoachReviews(new FirestoreStore(db), request.auth, input, {
      aggregate: async (org, coach) => {
        const data = (await db.collection(`orgs/${org}/coaches/${coach}/reviews`)
          .where('stars', '>=', 1).where('stars', '<=', 5)
          .aggregate({count: AggregateField.count(), total: AggregateField.sum('stars')}).get()).data();
        return {count:data.count,total:data.total};
      },
      latest: async (org, coach) => (await db.collection(`orgs/${org}/coaches/${coach}/reviews`)
        .orderBy('reviewedAtMillis','desc').limit(10).get()).docs.map(doc => ({id:doc.id,data:doc.data()})),
    });
    if (input?.action === 'lookupBranchAddress') return await lookupBranchAddress(new FirestoreStore(db), request.auth, input);
    if (adminAccountActions.has(input?.action)) {
      const auth = getAuth();
      const actor = await requireCurrentLifecycleIdentity(request.auth, uid => auth.getUser(uid));
      return await adminAccountAccess(new FirestoreStore(db), actor, input, {
        read: uid => auth.getUser(uid),
        setDisabled: (uid, disabled) => auth.updateUser(uid, { disabled }),
        revoke: uid => auth.revokeRefreshTokens(uid),
      });
    }
    if (input?.action === 'coachRosterAssignments') {
      requireVerifiedEmail(request.auth);
      const org = requiredIdentifier(input.organizationId, 'organizationId');
      if (!Array.isArray(input.coachIds) || input.coachIds.length > 60) throw new HttpsError('invalid-argument', 'Select up to 60 Coach profiles.');
      const ids = [...new Set<string>(input.coachIds.map((value: unknown) => requiredIdentifier(value, 'coachId')))];
      return await new FirestoreStore(db).transact(async tx => {
        await authorizeAdminReport(tx, request.auth!, org);
        const members = await tx.getAll!(ids.map(id => `orgs/${org}/members/${id}`));
        return { assignments: Object.fromEntries(ids.flatMap((id, i) => {
          const member = members[i];
          return member?.role === 'coach' && member.organizationId === org && Array.isArray(member.branchIds)
            ? [[id, member.branchIds]] : [];
        })) };
      });
    }
    if (input?.action === 'provisionCoach') {
      requireVerifiedEmail(request.auth);
      return await provisionCoach(new FirestoreStore(db), getAuth(), request.auth!, input);
    }
    if (input?.action === 'calendarEvents' || input?.action === 'calendarInsights' || input?.action === 'calendarCoaches') {
      return await readOperationsCalendar(db, request.auth, input);
    }
    if (input?.action === 'memberAnnouncements') {
      requireVerifiedEmail(request.auth);
      const org = requiredIdentifier(input.organizationId, 'organizationId');
      const afterId = input.afterId == null
        ? undefined : requiredIdentifier(input.afterId, 'afterId');
      return await readMemberAnnouncements(db, org, request.auth!.uid, afterId);
    }
    if (input?.action === 'branchReport') {
      requireVerifiedEmail(request.auth);
      const org = requiredIdentifier(input.organizationId, 'organizationId');
      const store = new FirestoreStore(db);
      await store.transact(tx => authorizeAdminReport(tx, request.auth!, org));
      const report = await readBranchReport(db, org, input);
      await store.transact(tx => authorizeAdminReport(tx, request.auth!, org));
      return report;
    }
    if (input?.action === 'branchStats' || input?.action === 'branchMembers') {
      requireVerifiedEmail(request.auth);
      const org = requiredIdentifier(input.organizationId, 'organizationId');
      const branchId = requiredIdentifier(input.branchId, 'branchId');
      const root = `orgs/${org}`;
      const store = new FirestoreStore(db);
      const authorize = () => store.transact(async tx => {
        await requireBookingOrganization(tx, org);
        if ((await currentBookingMembership(tx, org, request.auth!.uid)).role !== 'admin') {
          throw new HttpsError('permission-denied', 'Admin access is required.');
        }
        if (!await tx.get(`${root}/branches/${branchId}`)) {
          throw new HttpsError('not-found', 'Branch not found.');
        }
      });
      await authorize();
      if (input.action === 'branchMembers') {
        const query = typeof input.query === 'string' ? input.query.trim().toLowerCase().slice(0, 100) : '';
        const status = typeof input.status === 'string' ? input.status.toLowerCase() : 'all';
        const after = input.afterId === undefined ? undefined : requiredIdentifier(input.afterId, 'afterId');
        const users = db.collection('users').where('organizationId', '==', org);
        const snapshots = await Promise.all(['homeBranchId', 'primaryBranchId'].map(field =>
          users.where(field, '==', branchId).limit(501).get()));
        if (snapshots.some(snapshot => snapshot.size > 500)) {
          throw new HttpsError('resource-exhausted', 'Branch member list exceeds the available review limit.');
        }
        const ids = [...new Set(snapshots.flatMap(snapshot => snapshot.docs
          .filter(doc => (doc.get('homeBranchId') ?? doc.get('primaryBranchId')) === branchId)
          .map(doc => doc.id)))].filter(id => !after || id > after).sort();
        const members = [];
        for (let offset = 0; offset < ids.length && members.length < 21; offset += 50) {
          const batch = await db.getAll(...ids.slice(offset, offset + 50)
            .map(id => db.doc(`${root}/members/${id}`)));
          for (const doc of batch) {
            const data = doc.data();
            if (data?.organizationId !== org || data.role !== 'member' ||
              typeof data.status !== 'string' || (status !== 'all' && data.status !== status)) continue;
            const email = typeof data.email === 'string' ? data.email : '';
            const name = typeof data.displayName === 'string' ? data.displayName : email || doc.id;
            if (query && ![doc.id, name, email].some(value => value.toLowerCase().includes(query))) continue;
            members.push({ id: doc.id, name, email, status: data.status });
            if (members.length === 21) break;
          }
        }
        await authorize();
        return { records: members.slice(0, 20),
          ...(members.length > 20 ? { nextAfterId: members[19].id } : {}) };
      }
      const path = `${root}/branches/${branchId}`;
      const [coaches, equipment, bookings, visits] = await Promise.all([
        db.collection(`${root}/coaches`).where('branchIds', 'array-contains', branchId).count().get(),
        db.collection(`${path}/equipmentInventory`).aggregate({ units: AggregateField.sum('quantity') }).get(),
        db.collection(`${root}/bookings`).where('branchId', '==', branchId).count().get(),
        db.collection(`${path}/gymVisits`).count().get(),
      ]);
      await authorize();
      return { coaches: coaches.data().count, equipment: equipment.data().units,
        bookings: bookings.data().count, visits: visits.data().count };
    }
    if (input?.action === 'uploadBranchCover') {
      requireVerifiedEmail(request.auth);
      const org = requiredIdentifier(input.organizationId, 'organizationId');
      const uid = request.auth!.uid;
      const store = new FirestoreStore(db);
      const authorize = () => store.transact(async tx => {
        await requireBookingOrganization(tx, org);
        if ((await currentBookingMembership(tx, org, uid)).role !== 'admin') {
          throw new HttpsError('permission-denied', 'Admin access is required.');
        }
      });
      await authorize();
      const encoded = input.dataBase64;
      if (typeof encoded !== 'string' || encoded.length > 2796204) {
        throw new HttpsError('invalid-argument', 'Choose a JPG or PNG up to 2 MB.');
      }
      const bytes = Buffer.from(encoded, 'base64');
      const type = bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))
        ? 'image/png' : bytes.subarray(0, 3).equals(Buffer.from([255, 216, 255])) ? 'image/jpeg' : undefined;
      if (!type || bytes.length > 2 * 1024 * 1024 || bytes.toString('base64') !== encoded) {
        throw new HttpsError('invalid-argument', 'Choose a valid JPG or PNG.');
      }
      const digest = createHash('sha256').update(bytes).digest('hex');
      const url = await new FirebaseRewardCoverStore().upload(
        `orgs/${org}/branchCovers/${digest}`, bytes, type, digest);
      await authorize();
      return { url };
    }
    if (input && typeof input === 'object' && branchOperationsActions.has(input.action)) {
      return await branchOperations(new FirestoreStore(db), async (path, order, afterId) => {
        const collection = db.collection(path);
        let query = order === 'recent'
          ? collection.orderBy('checkedInAtMillis', 'desc').orderBy(FieldPath.documentId(), 'desc')
          : collection.orderBy(FieldPath.documentId());
        if (afterId) {
          if (order === 'id') query = query.startAfter(afterId);
          else {
            const cursor = await collection.doc(afterId).get();
            if (!cursor.exists) return [];
            query = query.startAfter(cursor);
          }
        }
        const snapshot = await query.limit(31).get();
        return snapshot.docs.map(doc => ({ id: doc.id, data: doc.data() }));
      }, request.auth, input);
    }
    return await branchManagement(new FirestoreStore(db), async (org, activeOnly, afterId) => {
      const branches = db.collection(`orgs/${org}/branches`);
      let query = (activeOnly ? branches.where('status', '==', 'active') : branches)
        .orderBy(FieldPath.documentId()).limit(26);
      if (afterId) query = query.startAfter(afterId);
      const snapshot = await query.get();
      return snapshot.docs.map(doc => ({ id: doc.id, data: doc.data() }));
    }, request.auth, request.data);
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    throw coachCommandError(error);
  }
});
