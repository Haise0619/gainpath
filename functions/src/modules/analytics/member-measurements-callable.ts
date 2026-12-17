import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {onCall,HttpsError} from 'firebase-functions/v2/https';
import {FirestoreStore} from '../../platform/firestore/firestore-store';
import {DomainError} from '../../platform/errors';
import {InputValidationError} from '../../platform/validation';
import {requireCurrentLifecycleIdentity} from '../../platform/current-identity';
import {memberMeasurements} from './member-measurements';
import {measurementPageReader} from './member-measurement-history';

export const memberMeasurementsCommand=onCall({region:'asia-southeast1',enforceAppCheck:true,timeoutSeconds:30,maxInstances:5},async request=>{
  try {
    const fresh=()=>requireCurrentLifecycleIdentity(request.auth,uid=>getAuth().getUser(uid));
    const auth=await fresh(),db=getFirestore();
    const result=await memberMeasurements(new FirestoreStore(db),auth,request.data,measurementPageReader(db));
    await fresh();return result;
  } catch(error) {
    if(error instanceof DomainError) throw new HttpsError(error.code,error.message);
    if(error instanceof InputValidationError) throw new HttpsError('invalid-argument',error.message);
    throw new HttpsError('unavailable','Could not confirm this measurement request. Retry the same saved request.');
  }
});
