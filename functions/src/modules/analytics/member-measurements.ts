import {createHash} from 'node:crypto';
import type {DocumentStore, TransactionPort} from '../../platform/firestore/store';
import {requireVerifiedEmail} from '../../platform/auth-context';
import {DomainError} from '../../platform/errors';
import {InputValidationError, requiredIdentifier} from '../../platform/validation';
import {currentBookingMembership, requireBookingOrganization} from '../coaching/booking-validation';
export type MeasurementPageReader = (path:string,before:{at:number;id:string}|undefined,limit:number)=>Promise<{measurements:unknown[];nextBefore:{at:number;id:string}|null}>;
export interface MeasurementResult {schemaVersion:1; measurement?:Record<string,unknown>; checkIn?:Record<string,unknown>; measurements?:unknown[];nextBefore?:{at:number;id:string}|null}
function number(value:unknown,min:number,max:number,label:string):number {
  if(typeof value!=='number'||!Number.isSafeInteger(value)||value<min||value>max) throw new InputValidationError(`Invalid ${label}.`);
  return value;
}
export async function memberMeasurements(store:DocumentStore,auth:{uid:string;token:Record<string,unknown>}|undefined,raw:unknown,page:MeasurementPageReader,clock=Date.now):Promise<MeasurementResult> {
  requireVerifiedEmail(auth);
  if(!raw||typeof raw!=='object'||Array.isArray(raw)) throw new InputValidationError('Invalid measurement request.');
  const input=raw as Record<string,unknown>;
  const action=input.action;
  if(input.schemaVersion!==1||!['record','checkIn','checkInStatus','list'].includes(String(action))) throw new InputValidationError('Unsupported measurement action.');
  const allowed=action==='checkInStatus'?['schemaVersion','organizationId','action','workoutId']:action==='list'?['schemaVersion','organizationId','action','before']:['schemaVersion','organizationId','action','requestId','weightGrams','measuredAtMillis',...(action==='checkIn'?['workoutId','effort','note']:[])];
  if(Object.keys(input).some(k=>!allowed.includes(k))) throw new InputValidationError('Unexpected measurement field.');
  const org=requiredIdentifier(input.organizationId,'organizationId'), uid=requiredIdentifier(auth!.uid,'userId');
  const root=`orgs/${org}/members/${uid}`;
  const authorize=async(tx:TransactionPort)=>{
    const member=await currentBookingMembership(tx,org,uid);
    await requireBookingOrganization(tx,org);
    if(member.role!=='member') throw new DomainError('permission-denied','Only members can record personal measurements.');
  };
  if(action==='checkInStatus') {
    const workoutId=requiredIdentifier(input.workoutId,'workoutId');
    return store.transact(async tx=>{
      await authorize(tx);const checkIn=await tx.get(`${root}/workoutCheckIns/${workoutId}`);
      return {schemaVersion:1,...(checkIn?{checkIn}:{})};
    });
  }
  if(action==='list') {
    let before:{at:number;id:string}|undefined;
    if(input.before!==undefined) {
      if(!input.before||typeof input.before!=='object'||Array.isArray(input.before)) throw new InputValidationError('Invalid history cursor.');
      const b=input.before as Record<string,unknown>;
      if(Object.keys(b).some(k=>!['at','id'].includes(k))) throw new InputValidationError('Invalid history cursor.');
      before={at:number(b.at,1,Number.MAX_SAFE_INTEGER,'history cursor'),id:requiredIdentifier(b.id,'cursor id')};
    }
    await store.transact(authorize);
    const result=await page(root+'/bodyMeasurements',before,50);
    await store.transact(authorize);
    return {schemaVersion:1,...result};
  }
  const requestId=requiredIdentifier(input.requestId,'requestId'),now=clock();
  const workoutId=action==='checkIn'?requiredIdentifier(input.workoutId,'workoutId'):undefined;
  const weightGrams=input.weightGrams===undefined?undefined:number(input.weightGrams,35000,160000,'weight (35–160 kg)');
  const measuredAtMillis=weightGrams===undefined?undefined:number(input.measuredAtMillis,1,now,'measurement date');
  if(weightGrams===undefined&&input.measuredAtMillis!==undefined) throw new InputValidationError('A measurement date requires a weight.');
  const effort=input.effort===undefined?undefined:number(input.effort,1,10,'difficulty');
  if(input.note!==undefined&&(typeof input.note!=='string'||input.note.length>500)) throw new InputValidationError('Use a note of at most 500 characters.');
  const note=typeof input.note==='string'?input.note.trim():undefined;
  if(action==='record'&&weightGrams===undefined||action==='checkIn'&&weightGrams===undefined&&effort===undefined&&!note) throw new InputValidationError('Enter a measurement, difficulty or note, or skip.');
  const payload={action,workoutId:workoutId??null,weightGrams:weightGrams??null,measuredAtMillis:measuredAtMillis??null,effort:effort??null,note:note??null};
  const digest=createHash('sha256').update(JSON.stringify(payload)).digest('hex');
  return store.transact(async tx=>{
    await authorize(tx);
    const receiptPath=`${root}/measurementRequests/${requestId}`;
    const receipt=await tx.get(receiptPath);
    if(receipt) {
      if(receipt.digest!==digest) throw new DomainError('already-exists','This save request contains different information.');
      return receipt.result as unknown as MeasurementResult;
    }
    const old=workoutId?await tx.get(`${root}/workoutCheckIns/${workoutId}`):undefined;
    if(old) throw new DomainError('already-exists','A check-in is already saved for this workout.');
    const measurement=weightGrams===undefined?undefined:{id:requestId,weightGrams,measuredAtMillis,recordedAtMillis:now,source:'selfReported',...(workoutId?{sourceWorkoutId:workoutId}:{})};
    const checkIn=workoutId?{workoutId,recordedAtMillis:now,source:'selfReported',...(effort!==undefined?{effort}:{}),...(note?{note}:{}),...(measurement?{measurementId:requestId}:{})}:undefined;
    const result:MeasurementResult={schemaVersion:1,...(measurement?{measurement}:{}),...(checkIn?{checkIn}:{})};
    if(measurement) tx.create(`${root}/bodyMeasurements/${requestId}`,measurement);
    if(checkIn) tx.create(`${root}/workoutCheckIns/${workoutId}`,checkIn);
    tx.create(receiptPath,{digest,result});
    return result;
  });
}
