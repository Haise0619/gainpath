import {dateEpoch} from '../coaching/coach-availability-contracts';

export const SEMANTIC_COACH_WHEN=['upcoming','today','tomorrow','next_week','date','sunday','monday','tuesday','wednesday','thursday','friday','saturday'] as const;
export interface SemanticCoachArgs {when?:typeof SEMANTIC_COACH_WHEN[number];localDate?:string;coachName?:string;branchName?:string;selectedBranch?:boolean;useCurrentCoach?:boolean;}
export function validSemanticCoachArgs(value:unknown):value is SemanticCoachArgs{
 if(!value||typeof value!=='object'||Array.isArray(value))return false;
 const a=value as Record<string,unknown>;
 if(Object.keys(a).some(key=>!['when','localDate','coachName','branchName','selectedBranch','useCurrentCoach'].includes(key)))return false;
 if(a.when!==undefined&&!SEMANTIC_COACH_WHEN.includes(a.when as any))return false;
 if(['coachName','branchName'].some(key=>a[key]!==undefined&&(typeof a[key]!=='string'||!String(a[key]).trim()||String(a[key]).length>120)))return false;
 if(['selectedBranch','useCurrentCoach'].some(key=>a[key]!==undefined&&typeof a[key]!=='boolean'))return false;
 if(a.branchName!==undefined&&a.selectedBranch===true||a.coachName!==undefined&&a.useCurrentCoach===true)return false;
 if(a.when==='date'){
  if(typeof a.localDate!=='string')return false;
  try{dateEpoch(a.localDate);}catch{return false;}
 }else if(a.localDate!==undefined)return false;
 return true;
}
export function resolveSemanticCoachDate(args:SemanticCoachArgs,calendar:{todayLocalDate:string;timeZone:string}):{localDate?:string;dayOffset?:0|1;upcoming?:true;searchFromLocalDate?:string}{
 const when=args.when??'upcoming',epoch=dateEpoch(calendar.todayLocalDate);
 const plus=(days:number)=>new Date(epoch+days*86400000).toISOString().slice(0,10);
 if(when==='date')return{localDate:args.localDate};
 if(when==='today'||when==='tomorrow')return{dayOffset:when==='today'?0:1};
 const weekday=new Date(epoch).getUTCDay();
 if(when==='next_week')return{searchFromLocalDate:plus((8-weekday)%7||7),upcoming:true};
 const target=['sunday','monday','tuesday','wednesday','thursday','friday','saturday'].indexOf(when);
 return target<0?{upcoming:true}:{localDate:plus((target-weekday+7)%7)};
}
