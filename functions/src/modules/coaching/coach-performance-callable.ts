import { getFirestore } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/v2/https';
import { FirestoreStore } from '../../platform/firestore/firestore-store';
import { coachCommandError } from './coach-profile-callables';
import { FirestoreBookingQueryReader } from './booking-query-reader';
import { getCoachPerformance } from './coach-performance-reads';
export const getCoachPerformanceCommand = onCall({ enforceAppCheck: true, timeoutSeconds: 120 }, async request => {
  try {
    const db = getFirestore();
    return await getCoachPerformance(new FirestoreStore(db), request.auth, request.data, {
      bookings: new FirestoreBookingQueryReader(db),
      reviews: async (org, coachId) => {
        const result = await db.collection(`orgs/${org}/coaches/${coachId}/reviews`).limit(2001).get();
        return result.docs.map(doc => ({ id: doc.id, data: doc.data() }));
      },
    });
  }
  catch (error) { throw coachCommandError(error); }
});
