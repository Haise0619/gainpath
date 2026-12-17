import {expect,it,vi} from 'vitest';
import {runGemini, withinAssistantDeadline, coachAvailabilityRequest, personalMetricsIntent, type AssistantMetrics} from '../src/modules/chatbot/chatbot-service';
import {validBookingToolArgs, mapAssistantCandidates} from '../src/modules/chatbot/assistant-booking-tools';

it('only permits fixed 60-minute new coaching suggestions',()=>{
 expect(validBookingToolArgs('get_coaching_options',{coachId:'coach',durationMinutes:30})).toBe(false);
 expect(validBookingToolArgs('get_coaching_options',{coachId:'coach',durationMinutes:60})).toBe(true);
});
it('bounds hung tool/provider work by a remaining deadline',async()=>{
 await expect(withinAssistantDeadline(new Promise(()=>{}),5)).rejects.toMatchObject({code:'deadline-exceeded'});
});
it('reads candidate pages at bounded concurrency without changing directory order',async()=>{
 let active=0,peak=0;
 const result=await mapAssistantCandidates([1,2,3,4,5,6],async value=>{
  active++;peak=Math.max(peak,active);await new Promise(resolve=>setTimeout(resolve,1));active--;return value*2;
 });
 expect(result).toEqual([2,4,6,8,10,12]);expect(peak).toBeGreaterThan(1);expect(peak).toBeLessThanOrEqual(4);
});
it('rejects oversized provider bodies before parsing generated content',async()=>{
 const response=new Response('x'.repeat(131073));
 await expect(runGemini('fixture','Explain warmup',[],async()=>({}),vi.fn().mockResolvedValue(response))).rejects.toMatchObject({code:'resource-exhausted'});
});
it('distinguishes provider timeouts and unavailable configuration without exposing raw details',async()=>{
 await expect(runGemini('fixture','Warmup',[],async()=>({}),vi.fn().mockRejectedValue(Object.assign(new Error('private transport detail'),{name:'AbortError'})))).rejects.toMatchObject({code:'deadline-exceeded'});
 await expect(runGemini('','Warmup',[],async()=>({}),vi.fn())).rejects.toMatchObject({code:'failed-precondition',details:{reason:'provider-configuration'}});
});
it('returns trusted terminal tool facts without paying for a discarded continuation',async()=>{
 const metrics:AssistantMetrics={providerRequests:0,toolCalls:0,inputTokens:0,outputTokens:0,thinkingTokens:0,usageComplete:true};
 const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({modelVersion:'fixture-model',usageMetadata:{promptTokenCount:120,candidatesTokenCount:20,thoughtsTokenCount:3},candidates:[{content:{parts:[{functionCall:{name:'list_coaches',args:{}}}]}}]})});
 const result=await runGemini('fixture','Find a coach',[],async()=>({bookingCreated:false}),fetcher,undefined,{metrics,terminalReply:()=> 'Trusted current Coaches'});
 expect(result).toBe('Trusted current Coaches');expect(fetcher).toHaveBeenCalledOnce();
 expect(metrics).toMatchObject({providerRequests:1,toolCalls:1,inputTokens:120,outputTokens:20,thinkingTokens:3,usageComplete:true,model:'fixture-model'});
 expect(JSON.stringify(metrics)).not.toContain('Find a coach');
});
it('understands concise booking-date questions and common tomorrow shorthand without treating old bookings as availability',()=>{
 for(const text of ['available coach in tomorrow','Which coach can I book tomorrow?','coaching tomorrow','any coaches available tmr?','find a trainer tmrw','avaliable coach tommorow'])expect(coachAvailabilityRequest(text)).toEqual({dayOffset:1});
 for(const text of ['I booked a coach tomorrow','cancel my booking tomorrow','reschedule my coach tomorrow','What is progressive overload?'])expect(coachAvailabilityRequest(text)).toBeUndefined();
 expect(coachAvailabilityRequest('Is Jackson available tomorrow?')).toEqual({ coachName: 'jackson', dayOffset: 1 });
 expect(coachAvailabilityRequest('Which coaches are available at this branch?')).toEqual({ selectedBranch: true, upcoming: true });
});
it('only routes genuine personal training-record intent to metrics, never arbitrary history or trends',()=>{
 for(const text of ['What did I eat yesterday?','I ate healthy yesterday, what can I eat today?','What benefits did I have last month?','What about my diet?','What about my chest equipment?','nutrition trends','Which equipment works my chest?','How many reps should I do?','How do I track progress?'])expect(personalMetricsIntent(text),text).toBe(false);
 for(const text of ['How many workouts have I completed?','How was my last workout?','Show my progress','What about my last session?','How far did I run yesterday?','Give me a summary of my progress.'])expect(personalMetricsIntent(text),text).toBe(true);
});

it('routes undated available-coach queries to upcoming dates without hijacking directory or historical requests',()=>{
 for(const text of ['available coach','Any coach available?','Show available coaches','有空的教练','Ada jurulatih tersedia?']) expect(coachAvailabilityRequest(text),text).toEqual({upcoming:true});
 expect(coachAvailabilityRequest('明天有空的教练')).toEqual({dayOffset:1});
 expect(coachAvailabilityRequest('Jurulatih tersedia esok')).toEqual({dayOffset:1});
 for(const text of ['Find a coach','I booked a coach today','取消明天的教练预约','Batalkan tempahan jurulatih esok']) expect(coachAvailabilityRequest(text),text).toBeUndefined();
});
it('recognizes Chinese and Malay private progress intent without classifying general fitness questions as history',()=>{
 for(const text of ['我的训练进度','显示我上次训练记录','Kemajuan latihan saya','Tunjukkan rekod senaman saya']) expect(personalMetricsIntent(text),text).toBe(true);
 for(const text of ['深蹲应该做几次','Bagaimana cara melakukan squat?']) expect(personalMetricsIntent(text),text).toBe(false);
});
it('asks Gemini to match English Chinese and Malay without sending previous public-mode history',async()=>{
 const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{text:'先热身。'}]}}]})});
 await runGemini('fixture','如何热身？',[{role:'user',text:'PRIVATE'}],async()=>({}),fetcher);
 const payload=JSON.parse(fetcher.mock.calls[0][1].body);
 expect(payload.systemInstruction.parts[0].text).not.toContain('Respond only in English');
 expect(payload.systemInstruction.parts[0].text).toContain('Chinese');expect(payload.systemInstruction.parts[0].text).toContain('Malay');
 expect(JSON.stringify(payload.contents)).not.toContain('PRIVATE');
});

it('keeps Chinese and Malay identifiers and measurements off the public provider',async()=>{
 for(const question of ['我的体重是80公斤，如何训练？','Berat saya 80 kg, cadangkan latihan','Nama saya Ali, cadangkan senaman']){
  const fetcher=vi.fn();await runGemini('fixture',question,[],async()=>({}),fetcher);expect(fetcher).not.toHaveBeenCalled();
 }
});
it('keeps named-branch availability with the canonical branch resolver',()=>{
 expect(coachAvailabilityRequest('available coach at Central tomorrow')).toBeUndefined();
 expect(coachAvailabilityRequest('available coach in tomorrow')).toEqual({dayOffset:1});
});

it('uses upcoming scope for undated availability and keeps explicit dates unchanged',()=>{
 expect(coachAvailabilityRequest('available coach')).toEqual({upcoming:true});
 expect(coachAvailabilityRequest('available coach today')).toEqual({dayOffset:0});
 expect(coachAvailabilityRequest('available coach tomorrow')).toEqual({dayOffset:1});
 expect(coachAvailabilityRequest('available coach 2026-11-29')).toEqual({localDate:'2026-11-29'});
});

it('routes the exact available coache report and bounded Coach misspellings to upcoming slot discovery',()=>{
 for(const question of ['available coache','available coachs','available coches','available caoch','available caoche','AVAILABLE COACHE?'])expect(coachAvailabilityRequest(question),question).toEqual({upcoming:true});
 expect(coachAvailabilityRequest('available coache tomorrow')).toEqual({dayOffset:1});
 expect(coachAvailabilityRequest('cancel my coache booking')).toBeUndefined();
 expect(coachAvailabilityRequest('available coachella tickets')).toBeUndefined();
});
