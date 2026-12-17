import {readFileSync} from 'node:fs';
import {initializeApp,deleteApp,type App} from 'firebase-admin/app';
import {getFirestore,type Firestore} from 'firebase-admin/firestore';
import {initializeTestEnvironment,assertFails,type RulesTestEnvironment} from '@firebase/rules-unit-testing';
import {doc,getDoc,setDoc} from 'firebase/firestore';
import {beforeAll,afterAll,beforeEach,it,expect} from 'vitest';
import {FirestoreStore} from '../src/platform/firestore/firestore-store';
import {memberMeasurements} from '../src/modules/analytics/member-measurements';
import {measurementPageReader} from '../src/modules/analytics/member-measurement-history';
let app:App,db:Firestore,env:RulesTestEnvironment;
const now=Date.parse('2026-12-04T08:00:00Z'),root='orgs/gym/members/member';
const auth={uid:'member',token:{email_verified:true}};
const command={schemaVersion:1,organizationId:'gym',action:'record',requestId:'entry1',weightGrams:72500,measuredAtMillis:now-1000};
beforeAll(async()=>{
  if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:18127')throw Error('Dedicated loopback measurement emulator required.');
  app=initializeApp({projectId:'demo-gainpath-measurements'},'measurements');db=getFirestore(app);
  env=await initializeTestEnvironment({projectId:'demo-gainpath-measurements',firestore:{host:'127.0.0.1',port:18127,rules:readFileSync('../firebase/firestore.rules','utf8')}});
});
afterAll(async()=>{await env?.cleanup();await db?.terminate();if(app)await deleteApp(app);});
beforeEach(async()=>{
  await env.clearFirestore();const b=db.batch();b.set(db.doc('users/member'),{organizationId:'gym'});b.set(db.doc('orgs/gym'),{status:'active'});b.set(db.doc(root),{organizationId:'gym',role:'member',status:'active',branchIds:[]});await b.commit();
});
function run(input:unknown){return memberMeasurements(new FirestoreStore(db),auth,input,measurementPageReader(db),()=>now);}
it('concurrent request replay creates exactly one measurement and receipt',async()=>{
  const results=await Promise.all([run(command),run(command),run(command)]);
  expect(results[0]).toEqual(results[1]);expect((await db.collection(root+'/bodyMeasurements').get()).size).toBe(1);
});
it('pages all records with timestamp and ID tie breaks including backdated entries',async()=>{
  const b=db.batch();for(let i=0;i<53;i++)b.set(db.doc(root+'/bodyMeasurements/m'+i.toString().padStart(2,'0')),{weightGrams:72500,measuredAtMillis:now-1000,recordedAtMillis:now});
  b.set(db.doc(root+'/bodyMeasurements/backdated'),{weightGrams:72000,measuredAtMillis:now-5000,recordedAtMillis:now});await b.commit();
  const first=await run({schemaVersion:1,organizationId:'gym',action:'list'});
  expect(first.measurements).toHaveLength(50);expect(first.nextBefore).toEqual({at:now-1000,id:'m03'});
  const last=await run({schemaVersion:1,organizationId:'gym',action:'list',before:first.nextBefore});
  expect(last.measurements).toHaveLength(4);expect(last.nextBefore).toBeNull();
  expect(new Set([...first.measurements!,...last.measurements!].map(r=>(r as {id:string}).id)).size).toBe(54);
});
it('unchanged Rules deny direct reads and writes to measurements, receipts and check-ins',async()=>{
  await run({...command,action:'checkIn',workoutId:'workout1',effort:5});
  for(const uid of ['member','other'])for(const path of ['bodyMeasurements/entry1','measurementRequests/entry1','workoutCheckIns/workout1']){
    const client=env.authenticatedContext(uid,{email_verified:true}).firestore();
    await assertFails(getDoc(doc(client,root+'/'+path)));await assertFails(setDoc(doc(client,root+'/'+path),{injected:true}));
  }
});
