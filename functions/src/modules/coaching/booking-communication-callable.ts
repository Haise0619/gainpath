import { getFirestore } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/v2/https';
import { FirestoreStore } from '../../platform/firestore/firestore-store';
import { coachCommandError } from './coach-profile-callables';
import { bookingCommunication } from './booking-communication-service';
import { pairConversation } from './pair-conversation-service';
import { FirestoreConversationStore } from './pair-conversation-store';
import {getAuth} from 'firebase-admin/auth';
import {requireCurrentLifecycleIdentity} from '../../platform/current-identity';

export const bookingCommunicationCommand = onCall({ enforceAppCheck: true }, async request => {
  try {
    if(request.data?.schemaVersion===3){
      const auth=await requireCurrentLifecycleIdentity(request.auth,uid=>getAuth().getUser(uid));
      return await pairConversation(new FirestoreConversationStore(getFirestore()),auth,{...request.data,schemaVersion:2},Date.now,{includeMedia:true});
    }
    if (request.data?.schemaVersion === 2) return await pairConversation(new FirestoreConversationStore(getFirestore()), request.auth, request.data);
    return await bookingCommunication(new FirestoreStore(getFirestore()), request.auth, request.data);
  }
  catch (error) { throw coachCommandError(error); }
});
