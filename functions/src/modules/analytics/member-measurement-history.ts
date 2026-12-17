import {FieldPath,type Firestore} from 'firebase-admin/firestore';
import type {MeasurementPageReader} from './member-measurements';
export function measurementPageReader(db:Firestore):MeasurementPageReader {
  return async(path,before,limit)=>{
    let q=db.collection(path).orderBy('measuredAtMillis','desc').orderBy(FieldPath.documentId(),'desc').limit(limit+1);
    if(before) q=q.startAfter(before.at,before.id);
    const docs=(await q.get()).docs,rows=docs.slice(0,limit),last=rows.at(-1);
    return {measurements:rows.map(d=>({...d.data(),id:d.id})),nextBefore:docs.length>limit&&last?{at:last.data().measuredAtMillis as number,id:last.id}:null};
  };
}
