import {expect,it,vi} from 'vitest';
import {validSemanticCoachArgs,resolveSemanticCoachDate} from '../src/modules/chatbot/semantic-coaching';
import {TOOL_REGISTRY} from '../src/modules/chatbot/chatbot-service';
it('registers a read-only public semantic Coach search without personal identifiers',()=>{
 const tool=TOOL_REGISTRY.find(t=>t.name==='search_coach_availability');expect(tool).toMatchObject({dataClassification:'public',readOnly:true});
 expect(validSemanticCoachArgs({when:'next_week',coachName:'Jackson'})).toBe(true);
 for(const args of [{memberId:'other'},{when:'date'},{when:'upcoming',localDate:'2026-11-30'},{useCurrentCoach:'yes'},{when:'date',localDate:'2026-02-30'}])expect(validSemanticCoachArgs(args)).toBe(false);
});
it('resolves next week and weekdays from the organization calendar with exact dates preserved',()=>{
 const calendar={todayLocalDate:'2026-11-27',timeZone:'Asia/Kuala_Lumpur'};
 expect(resolveSemanticCoachDate({when:'next_week'},calendar)).toEqual({searchFromLocalDate:'2026-11-30',upcoming:true});
 expect(resolveSemanticCoachDate({when:'monday'},calendar)).toEqual({localDate:'2026-11-30'});
 expect(resolveSemanticCoachDate({when:'date',localDate:'2026-12-03'},calendar)).toEqual({localDate:'2026-12-03'});
 expect(resolveSemanticCoachDate({when:'friday'},calendar)).toEqual({localDate:'2026-11-27'});
 expect(resolveSemanticCoachDate({when:'next_week'},{...calendar,todayLocalDate:'2026-11-30'})).toEqual({searchFromLocalDate:'2026-12-07',upcoming:true});
});
