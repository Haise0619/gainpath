import {describe, expect, it} from 'vitest';
import {memberMeasurements, type MeasurementPageReader} from '../src/modules/analytics/member-measurements';
import {MemoryStore} from './memory-store';

const now = Date.parse('2026-12-04T08:00:00Z');
const auth = {uid:'member', token:{email_verified:true}};
const root = 'orgs/gym/members/member';
function fixture() {
  const s = new MemoryStore();
  s.documents.set('users/member',{organizationId:'gym'});
  s.documents.set('orgs/gym',{status:'active'});
  s.documents.set(root,{organizationId:'gym',role:'member',status:'active',branchIds:[]});
  return s;
}
const record = {schemaVersion:1,organizationId:'gym',action:'record',requestId:'request1',weightGrams:72500,measuredAtMillis:now-1000};
const reader: MeasurementPageReader = async()=>({measurements:[],nextBefore:null});
describe('member measurement history',()=>{
  it('reads only this member check-in status so reopening does not offer a duplicate',async()=>{
    const s=fixture();const status={schemaVersion:1,organizationId:'gym',action:'checkInStatus',workoutId:'local-session'};
    expect((await memberMeasurements(s,auth,status,reader,()=>now)).checkIn).toBeUndefined();
    await memberMeasurements(s,auth,{...status,action:'checkIn',requestId:'status-test',effort:5},reader,()=>now);
    expect((await memberMeasurements(s,auth,status,reader,()=>now)).checkIn).toMatchObject({workoutId:'local-session',effort:5});
  });
  it('preserves decimal weight and server recorded time without changing profile',async()=>{
    const s=fixture(); const r=await memberMeasurements(s,auth,record,reader,()=>now);
    expect(r.measurement).toMatchObject({id:'request1',weightGrams:72500,measuredAtMillis:now-1000,recordedAtMillis:now});
    expect(s.documents.has('orgs/gym/profiles/member')).toBe(false);
  });
  it.each([35000,160000])('accepts the existing profile boundary %i grams',async(weightGrams)=>{
    expect((await memberMeasurements(fixture(),auth,{...record,weightGrams},reader,()=>now)).measurement).toMatchObject({weightGrams});
  });
  it.each([34999,160001,NaN,Infinity,72500.1])('rejects invalid grams %s',async(weightGrams)=>{
    await expect(memberMeasurements(fixture(),auth,{...record,weightGrams},reader,()=>now)).rejects.toThrow();
  });
  it('rejects future and missing measurement dates',async()=>{
    for(const measuredAtMillis of [now+1,0,undefined]) await expect(memberMeasurements(fixture(),auth,{...record,measuredAtMillis},reader,()=>now)).rejects.toThrow();
  });
  it('retries one immutable request and rejects changed payload',async()=>{
    const s=fixture();const first=await memberMeasurements(s,auth,record,reader,()=>now);
    expect(await memberMeasurements(s,auth,record,reader,()=>now+1000)).toEqual(first);
    await expect(memberMeasurements(s,auth,{...record,weightGrams:73000},reader,()=>now)).rejects.toThrow();
    expect([...s.documents.keys()].filter(k=>k.includes('/bodyMeasurements/'))).toHaveLength(1);
  });
  it('stores a check-in without requiring weight or awarding workout credit',async()=>{
    const s=fixture();await memberMeasurements(s,auth,{schemaVersion:1,organizationId:'gym',action:'checkIn',requestId:'check1',workoutId:'local-session',effort:7,note:'Challenging'},reader,()=>now);
    expect(s.documents.get(root+'/workoutCheckIns/local-session')).toMatchObject({effort:7,note:'Challenging',source:'selfReported'});
    expect([...s.documents.keys()].some(k=>k.includes('bodyMeasurements')||k.includes('reward'))).toBe(false);
  });
  it('atomically links a personal measurement and check-in and permits one check-in per workout',async()=>{
    const s=fixture();const input={...record,action:'checkIn',workoutId:'routine1',effort:5};
    await memberMeasurements(s,auth,input,reader,()=>now);
    expect(s.documents.get(root+'/workoutCheckIns/routine1')?.measurementId).toBe('request1');
    await expect(memberMeasurements(s,auth,{...input,requestId:'other',effort:8},reader,()=>now)).rejects.toThrow();
    expect(s.documents.has(root+'/bodyMeasurements/other')).toBe(false);
  });
  it.each([{effort:0},{effort:11},{effort:1.5},{note:'x'.repeat(501)},{}])('rejects invalid or empty check-ins %s',async extra=>{
    await expect(memberMeasurements(fixture(),auth,{schemaVersion:1,organizationId:'gym',action:'checkIn',requestId:'check1',workoutId:'local1',...extra},reader,()=>now)).rejects.toThrow();
  });
  it('denies unverified, inactive, non-member and cross-organization access',async()=>{
    const s=fixture();
    await expect(memberMeasurements(s,{...auth,token:{email_verified:false}},record,reader,()=>now)).rejects.toThrow();
    await expect(memberMeasurements(s,auth,{...record,organizationId:'other'},reader,()=>now)).rejects.toThrow();
    for(const patch of [{status:'inactive'},{role:'coach'}]) {
      const other=fixture();other.documents.set(root,{...other.documents.get(root),...patch});
      await expect(memberMeasurements(other,auth,record,reader,()=>now)).rejects.toThrow();
    }
  });
  it('rejects caller-controlled identity, paths, cursor and unknown fields',async()=>{
    for(const extra of [{userId:'other'},{rootPath:'other'},{action:'list',before:{at:now,id:'../other'}},{unexpected:true}]) {
      await expect(memberMeasurements(fixture(),auth,{...record,...extra},reader,()=>now)).rejects.toThrow();
    }
  });
  it('paginates with an exact timestamp and id and reauthorizes before returning',async()=>{
    const s=fixture();let calls=0;
    const page:MeasurementPageReader=async(path,before,limit)=>{
      calls++;expect(path).toBe(root+'/bodyMeasurements');expect(before).toEqual({at:now-1000,id:'entry2'});expect(limit).toBe(50);
      s.documents.set(root,{...s.documents.get(root),status:'inactive'});
      return {measurements:[],nextBefore:null};
    };
    await expect(memberMeasurements(s,auth,{schemaVersion:1,organizationId:'gym',action:'list',before:{at:now-1000,id:'entry2'}},page,()=>now)).rejects.toThrow();
    expect(calls).toBe(1);
  });
});

it('keeps every completed-workout weight and retries without duplicate records',async()=>{
 const s=fixture();const base={schemaVersion:1,organizationId:'gym',action:'checkIn',measuredAtMillis:now-1000};
 await memberMeasurements(s,auth,{...base,workoutId:'workout1',requestId:'weight1',weightGrams:72000},reader,()=>now);
 const next={...base,workoutId:'workout2',requestId:'weight2',weightGrams:71900};
 await memberMeasurements(s,auth,next,reader,()=>now);await memberMeasurements(s,auth,next,reader,()=>now);
 const weights=[...s.documents].filter(([p])=>p.includes('/bodyMeasurements/'));
 expect(weights).toHaveLength(2);
 expect(s.documents.get(root+'/bodyMeasurements/weight1')).toMatchObject({weightGrams:72000,sourceWorkoutId:'workout1'});
 expect(s.documents.get(root+'/bodyMeasurements/weight2')).toMatchObject({weightGrams:71900,sourceWorkoutId:'workout2'});
});
