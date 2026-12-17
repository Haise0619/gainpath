import { describe, expect, it, vi } from 'vitest';
import {paidMemberFixture} from './booking-fixture';
import { fitnessAssistantHandler, fitnessAssistantCommand } from '../src/modules/chatbot/chatbot-callable';
function fixture() {
  const records: Record<string, any> = {
    'users/u': { organizationId: 'g' }, 'orgs/g': { status: 'active' },
    'orgs/g/settings/booking': {schemaVersion:1,policyVersion:'booking-v1',timeZone:'Asia/Kuala_Lumpur',maxActiveBookingsPerMemberPerDay:1,holdMinutes:15},
    'orgs/g/members/u': { organizationId: 'g', role: 'member', status: 'active', branchIds: [] },
    'orgs/g/chatbotDisclaimer/config': { text: 'Education only.', revision: 2, isActive: true },
  };
  const set = vi.fn((path: string, data: any) => { records[path] = data; });
  const db = { doc: (p: string) => p, runTransaction: async (fn: any) => fn({ get: async (p: string) => ({data: () => records[p]}), getAll: async (...paths: string[]) => paths.map(p => ({ data: () => records[p] })), set }), collection: vi.fn(() => ({ where: () => ({ limit: () => ({ get: async () => ({ docs: [], size: 0 }) }) }) })) } as any;
  const request = (data: any) => ({ app: { appId: 'app' }, auth: { uid: 'u', token: { email_verified: true } }, data: { organizationId: 'g', ...data } }) as any;
  return { records, set, db, request };
}
describe('fitness assistant actual handler', () => {
  it('answers nearby gym questions with the local branch directory and no provider call', async () => {
    const f = fixture();
    f.records['orgs/g/members/u/chatbot/state'] = { acknowledgedRevision: 2 };
    const fetcher = vi.fn<typeof fetch>();
    const result = await fitnessAssistantHandler(
      f.request({ action: 'reply', text: 'Which gym is nearest to me?' }),
      { db: f.db, fetcher },
    );
    expect(result).toMatchObject({ text: expect.stringContaining('Find a gym'),
      sources: ['branch_directory'], telemetry: { providerRequests: 0 } });
    expect(fetcher).not.toHaveBeenCalled();
  });
  it.each([
    ['Which equipment works my chest?','Your chest is targeted by the chest press. Adjust the seat before exercising.'],
    ['what can i eat healthy','Choose vegetables, whole grains and protein. Your body is supported by a varied diet.'],
    ['Which equipment works my chest?','Your chest muscles are worked by the chest press; you need a comfortable load.'],
    ['What gym machines are good for chest day?','Try a chest press or cable fly. Dumbbell presses are another option.'],
    ['Can I train my chest with a dumbbell at home?','Yes. A dumbbell floor press is a simple option.'],
  ])('answers generic %s without substituting private progress',async(question,answer)=>{
    const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
    const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{text:answer}]}}]})});
    for(const mode of ['public','private-approved']){
      vi.stubEnv('GEMINI_CHAT_DATA_MODE',mode);
      try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:question}),{db:f.db,apiKey:'fixture',fetcher});
      expect(result.text).toBe(answer);expect(result.sources??[]).not.toContain('get_my_progress');expect(f.db.collection).not.toHaveBeenCalled();
      const payload = JSON.parse(fetcher.mock.lastCall![1].body);
      expect(payload.tools[0].functionDeclarations.map((t: any) => t.name)).not.toContain('find_equipment');
      expect(payload.systemInstruction.parts[0].text).toContain('general equipment recommendations');}
      finally{vi.unstubAllEnvs();}
    }
  });
  it.each(['What equipment does GainPath have?', 'What chest machines are available at my gym?', 'Do you have a bench?', 'Show me your equipment inventory'])(
    'answers explicit inventory from the scoped active catalog for %s', async question => {
      const f = fixture();
      f.records['orgs/g/members/u/chatbot/state'] = { acknowledgedRevision: 2 };
      const get = vi.fn().mockResolvedValue({
        docs: [{ data: () => ({ name: 'Cable station', muscleGroup: 'Chest and back' }) }],
        size: 1,
      });
      const limit = vi.fn(() => ({ get }));
      const where = vi.fn(() => ({ limit }));
      f.db.collection.mockReturnValue({ where });
      const fetcher = vi.fn();
      const reply: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: question }), { db: f.db, fetcher });
      expect(reply.text).toContain('Cable station');
      expect(reply.text).toContain('Chest and back');
      expect(reply.sources).toEqual(['find_equipment']);
      expect(f.db.collection.mock.calls).toEqual([['orgs/g/gymEquipment']]);
      expect(where.mock.calls).toEqual([['isActive', '==', true]]);
      expect(fetcher).not.toHaveBeenCalled();
    },
  );
  it('distinguishes an empty equipment catalog from current branch availability', async () => {
    const f = fixture();
    f.records['orgs/g/members/u/chatbot/state'] = { acknowledgedRevision: 2 };
    const reply: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: 'What equipment is available at GainPath?' }), { db: f.db });
    expect(reply.text).toContain('couldn’t find any active equipment entries');
    expect(reply.text).toContain('confirm what’s available at your branch');
    expect(reply.telemetry.providerRequests).toBe(0);
  });
  it('does not consult private progress when a generic provider answer invents a personal fact or fails',async()=>{
    const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
    const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{text:'You completed 999 workouts.'}]}}]})});
    const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'Which equipment works my chest?'}),{db:f.db,apiKey:'fixture',fetcher});
    expect(result.text).toContain('cannot verify');expect(result.text).not.toContain('999');expect(f.db.collection).not.toHaveBeenCalled();
    fetcher.mockRejectedValue(Error('offline'));
    await expect(fitnessAssistantHandler(f.request({action:'reply',text:'what can i eat healthy'}),{db:f.db,apiKey:'fixture',fetcher})).rejects.toMatchObject({code:'unavailable'});
    expect(f.db.collection).not.toHaveBeenCalled();
  });
  it('does not read personal metrics for an unrelated question even if a private-mode model requests the tool',async()=>{
    const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};vi.stubEnv('GEMINI_CHAT_DATA_MODE','private-approved');
    const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'get_my_progress',args:{}}}]}}]})});
    try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'Which equipment works my chest?'}),{db:f.db,apiKey:'fixture',fetcher});
    expect(result.text).toContain('cannot verify');expect(f.db.collection).not.toHaveBeenCalled();expect(fetcher).toHaveBeenCalledOnce();expect(result.sources??[]).not.toContain('get_my_progress');}
    finally{vi.unstubAllEnvs();}
  });
  it('returns concise coach empty state with a trusted structured result', async () => {
    const f = fixture();
    Object.assign(f.records,paidMemberFixture('orgs/g','g','u',Date.now()));
    f.records['orgs/g/members/u/chatbot/state'] = {acknowledgedRevision:2};
    f.db.collection = () => ({where:()=>({orderBy:()=>({limit:()=>({get:async()=>({docs:[]})})})})});
    const fetcher = vi.fn().mockResolvedValueOnce({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'list_coaches',args:{}}}]}}]})}).mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{text:'Directory checked.'}]}}]})});
    const reply:any = await fitnessAssistantHandler(f.request({action:'reply',text:'Find a coach'}),{db:f.db,apiKey:'fixture',fetcher});
    expect(reply.coachSuggestions).toEqual([]);
    expect(reply.text).toContain('No eligible published Coaches');expect(reply.text).toContain('Availability has not been checked');
  });
  it('binds secret and rejects missing App Check/auth', async () => {
    expect(fitnessAssistantCommand.__endpoint.secretEnvironmentVariables).toContainEqual(expect.objectContaining({ key: 'GEMINI_API_KEY' }));
    await expect(fitnessAssistantHandler({ data: {} } as any)).rejects.toMatchObject({ code: 'unauthenticated' });
    await expect(fitnessAssistantHandler({ app: {}, data: {} } as any)).rejects.toMatchObject({ code: 'unauthenticated' });
  });
  it('requires canonical active member, organization and current disclaimer acknowledgement', async () => {
    const f = fixture();
    await expect(fitnessAssistantHandler(f.request({ action: 'reply', text: 'Hi' }), { db: f.db })).rejects.toMatchObject({ code: 'failed-precondition' });
    await expect(fitnessAssistantHandler(f.request({ action: 'acknowledge', disclaimerRevision: 1 }), { db: f.db })).rejects.toMatchObject({ code: 'failed-precondition' });
    f.records['users/u'].organizationId = 'other';
    await expect(fitnessAssistantHandler(f.request({ action: 'bootstrap' }), { db: f.db })).rejects.toMatchObject({ code: 'permission-denied' });
  });
  it('stores only explicit bookmarks, feedback, acknowledgement and limiter, never conversation', async () => {
    const f = fixture();
    await fitnessAssistantHandler(f.request({ action: 'acknowledge', disclaimerRevision: 2 }), { db: f.db });
    const response: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: 'My progress', deviceProgress: { sessions: [{ sessionId: 's', startedAtMillis: Date.now() - 20000, endedAtMillis: Date.now() - 10000, repetitions: 12, formScorePercent: 80 }] } }), { db: f.db });
    expect(response.text).toContain('device additionally reports 1 sessions and 12 repetitions');
    expect(response.text).toContain('unverified');
    expect(JSON.stringify(f.records)).not.toContain('My progress');
    await fitnessAssistantHandler(f.request({ action: 'bookmark', text: response.text }), { db: f.db });
    await fitnessAssistantHandler(f.request({ action: 'rate', responseId: response.responseId, helpful: true }), { db: f.db });
    const state = f.records['orgs/g/members/u/chatbot/state'];
    expect(state.bookmarks).toEqual([response.text]);
    expect(state.ratings[0].helpful).toBe(true);
    expect(f.set.mock.calls.every(([path]) => path === 'orgs/g/members/u/chatbot/state')).toBe(true);
  });
  it('limits replies across requests using persisted state before upstream calls', async () => {
    const f = fixture();
    f.records['orgs/g/members/u/chatbot/state'] = { acknowledgedRevision: 2, rateWindowMillis: Date.now(), rateCount: 10 };
    await expect(fitnessAssistantHandler(f.request({ action: 'reply', text: 'Hi' }), { db: f.db })).rejects.toMatchObject({ code: 'resource-exhausted' });
  });
  it('rejects nonmembers, inactive config, unverified email and stale lifecycle sessions', async () => {
    for (const change of [
      (f: ReturnType<typeof fixture>) => { f.records['orgs/g/members/u'].role = 'coach'; },
      (f: ReturnType<typeof fixture>) => { f.records['orgs/g/members/u'].status = 'pendingDeletion'; },
      (f: ReturnType<typeof fixture>) => { f.records['orgs/g'].status = 'inactive'; },
      (f: ReturnType<typeof fixture>) => { f.records['users/u'].accountLifecycle = { state: 'active', sessionNotBeforeSeconds: 100 }; },
    ]) {
      const f = fixture(); change(f);
      await expect(fitnessAssistantHandler(f.request({ action: 'bootstrap' }), { db: f.db })).rejects.toMatchObject({ code: 'permission-denied' });
    }
    const f = fixture();
    f.records['orgs/g/chatbotDisclaimer/config'].isActive = false;
    await expect(fitnessAssistantHandler(f.request({ action: 'bootstrap' }), { db: f.db })).rejects.toMatchObject({ code: 'failed-precondition' });
    const request = f.request({ action: 'bootstrap' }); request.auth.token.email_verified = false;
    await expect(fitnessAssistantHandler(request, { db: f.db })).rejects.toMatchObject({ code: 'permission-denied' });
  });
  it('bounds bookmark and ratings cardinality and keeps workout planning on AI path', async () => {
    const f = fixture();
    f.records['orgs/g/members/u/chatbot/state'] = { acknowledgedRevision: 2, bookmarks: Array.from({ length: 50 }, (_, i) => `saved ${i}`), ratings: Array.from({ length: 100 }, (_, i) => ({ responseId: `r${i}`, helpful: true, atMillis: 1 })) };
    await fitnessAssistantHandler(f.request({ action: 'bookmark', text: 'new bookmark' }), { db: f.db });
    await fitnessAssistantHandler(f.request({ action: 'rate', responseId: 'new', helpful: false }), { db: f.db });
    expect(f.records['orgs/g/members/u/chatbot/state'].bookmarks).toHaveLength(50);
    expect(f.records['orgs/g/members/u/chatbot/state'].ratings).toHaveLength(100);
    const fetcher = vi.fn().mockResolvedValue({ ok: true, json: async () => ({ candidates: [{ content: { parts: [{ text: 'Start with a comfortable warm-up.' }] } }] }) });
    const result: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: 'Plan my workout' }), { db: f.db, apiKey: 'key', fetcher });
    expect(result.text).toBe('Start with a comfortable warm-up.'); expect(fetcher).toHaveBeenCalledOnce();
  });
  it('rechecks revocation before tool reads and before returning provider text', async () => {
    for (const tool of [true, false]) {
      const f = fixture();
      f.records['orgs/g/members/u/chatbot/state'] = { acknowledgedRevision: 2 };
      const fetcher = vi.fn().mockImplementation(async () => {
        f.records['orgs/g/members/u'].status = 'pendingDeletion';
        return { ok: true, json: async () => ({ candidates: [{ content: { parts: tool ? [{ functionCall: { name: 'list_coaches', args: {} } }] : [{ text: 'Here is your advice.' }] } }] }) };
      });
      await expect(fitnessAssistantHandler(f.request({ action: 'reply', text: 'Tell me about equipment' }), { db: f.db, apiKey: 'key', fetcher })).rejects.toMatchObject({ code: 'permission-denied' });
      expect(f.db.collection).not.toHaveBeenCalled();
    }
  });
  it('uses facts for personal count questions and replaces unsupported provider metrics', async () => {
    const f = fixture();
    f.records['orgs/g/members/u/chatbot/state'] = { acknowledgedRevision: 2 };
    const fetcher = vi.fn().mockResolvedValue({ ok: true, json: async () => ({ candidates: [{ content: { parts: [{ text: 'You completed 999 sessions.' }] } }] }) });
    const direct: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: 'How many workouts have I completed?' }), { db: f.db, apiKey: 'key', fetcher });
    expect(fetcher).not.toHaveBeenCalled(); expect(direct.text).toContain('0 accepted workout sessions');
    const invented: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: 'Encourage me today' }), { db: f.db, apiKey: 'key', fetcher });
    expect(invented.text).not.toContain('999'); expect(invented.text).toContain('cannot verify');expect(invented.sources??[]).not.toContain('get_my_progress');
    fetcher.mockResolvedValue({ ok: true, json: async () => ({ candidates: [{ content: { parts: [{ text: 'Try 3 sets of 12 repetitions with a comfortable load.' }] } }] }) });
    const plan: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: 'Plan my workout' }), { db: f.db, apiKey: 'key', fetcher });
    expect(plan.text).toContain('3 sets of 12');
  });
  it('guards historical distance questions and spelled-out personal activity claims', async () => {
    const f = fixture();
    f.records['orgs/g/members/u/chatbot/state'] = { acknowledgedRevision: 2 };
    const fetcher = vi.fn();
    const distance: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: 'How far did I run yesterday?' }), { db: f.db, apiKey: 'key', fetcher });
    expect(fetcher).not.toHaveBeenCalled();
    expect(distance.text).toContain('Distance, calories burned, weight changes, and other measurements are unavailable');
    for (const claim of ['You ran 5 km yesterday.', 'You completed twelve sessions.', 'You walked five miles.', 'You burned many calories.', 'Your recovery improved last week.']) {
      fetcher.mockResolvedValue({ ok: true, json: async () => ({ candidates: [{ content: { parts: [{ text: claim }] } }] }) });
      const result: any = await fitnessAssistantHandler(f.request({ action: 'reply', text: 'Encourage me today' }), { db: f.db, apiKey: 'key', fetcher });
      expect(result.text).not.toBe(claim); expect(result.text).toContain('cannot verify');expect(result.sources??[]).not.toContain('get_my_progress');
    }
  });
});

it.each(['available coach','今天有教练吗','Ada jurulatih tersedia?'])('resolves %s from verified requested slots without a provider call',async question=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockResolvedValue({schemaVersion:1,localDate:'2026-11-27',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60,expiresAtMillis:Date.now()+300000,truncated:false,items:[{coachId:'coach',name:'Fixture Coach',branchId:'branch',branchName:'Central',startAtMillis:Date.now()+3600000,endAtMillis:Date.now()+7200000,startLabel:'17:00',endLabel:'18:00',amountMinor:10000,currency:'MYR'}]});
 const fetcher=vi.fn();
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:question}),{db:f.db,fetcher});
 expect(result.coachAvailability.items[0].name).toBe('Fixture Coach');expect(slots).toHaveBeenCalledWith(question==='今天有教练吗'?{dayOffset:0,branchId:undefined}:{upcoming:true,branchId:undefined});expect(fetcher).not.toHaveBeenCalled();expect(result.text).not.toContain('No eligible');}
 finally{slots.mockRestore();}
});
it.each(['已预约成功','Tempahan anda berjaya disahkan'])('blocks invented booking confirmation in %s',async answer=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{text:answer}]}}]})});
 const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'Explain warming up'}),{db:f.db,apiKey:'fixture',fetcher});
 expect(result.text).toContain('I have not booked');expect(f.db.collection).not.toHaveBeenCalled();
});

it('returns the actual upcoming bookable date rather than restricting an undated request to today',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockResolvedValue({schemaVersion:1,localDate:'2026-11-28',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60,expiresAtMillis:Date.now()+300000,truncated:false,items:[{coachId:'coach',name:'Fixture Coach',branchId:'branch',branchName:'Central',startAtMillis:Date.now()+86400000,endAtMillis:Date.now()+90000000,startLabel:'10:00',endLabel:'11:00',amountMinor:10000,currency:'MYR'}]});
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'available coach'}),{db:f.db,fetcher:vi.fn()});
 expect(slots).toHaveBeenCalledWith({upcoming:true,branchId:undefined});expect(result.coachAvailability.localDate).toBe('2026-11-28');expect(result.text).not.toContain('Today');}
 finally{slots.mockRestore();}
});
it('uses a truthful date-range plain reply when an undated search finds no bookable times',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockImplementation(async function(this:InstanceType<typeof AssistantBookingTools>){
  this.availabilityDirectory=[{coachId:'coach',name:'Fixture Coach'}];
  return {schemaVersion:1,localDate:'2026-12-03',searchedFromLocalDate:'2026-11-27',searchedThroughLocalDate:'2026-12-03',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60,expiresAtMillis:Date.now()+300000,truncated:false,items:[]};
 });
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'available coach'}),{db:f.db,fetcher:vi.fn()});
 expect(result.coachAvailability).toBeUndefined();expect(result.coachSuggestions).toBeUndefined();expect(result.text).toContain('1 eligible published Coach');expect(result.text).toContain('2026-11-27 – 2026-12-03');expect(result.text).toContain('no bookable 60-minute times');}
 finally{slots.mockRestore();}
});

it('routes available coache directly to verified upcoming availability rather than a provider directory result',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const available=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockResolvedValue({schemaVersion:1,localDate:'2026-11-30',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60,expiresAtMillis:Date.now()+300000,truncated:false,items:[{coachId:'coach',name:'Fixture Coach',branchId:'branch',branchName:'Central',startAtMillis:Date.now()+86400000,endAtMillis:Date.now()+90000000,startLabel:'10:00',endLabel:'11:00',amountMinor:10000,currency:'MYR'}]});
 const fetcher=vi.fn();
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'available coache'}),{db:f.db,fetcher});
 expect(available).toHaveBeenCalledWith({upcoming:true,branchId:undefined});expect(result.coachAvailability.localDate).toBe('2026-11-30');expect(result.coachAvailability.items[0].name).toBe('Fixture Coach');expect(result.coachSuggestions).toBeUndefined();expect(fetcher).not.toHaveBeenCalled();}
 finally{available.mockRestore();}
});

it('preserves verified Coach directory results when a later tool page is empty',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');let page=0;
 const directory=vi.spyOn(AssistantBookingTools.prototype,'execute').mockImplementation(async()=>++page===1?{items:[{coachId:'coach-1',name:'Fixture Coach',branchName:'Central',amountMinor:10000,currency:'MYR'}],nextAfterCoachId:'coach-1'}:{items:[]});
 const fetcher=vi.fn().mockResolvedValueOnce({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'list_coaches',args:{}}},{functionCall:{name:'list_coaches',args:{afterCoachId:'coach-1'}}}]}}]})}).mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{text:'Directory checked.'}]}}]})});
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'Find a coach'}),{db:f.db,apiKey:'fixture',fetcher});
 expect(result.coachSuggestions).toEqual([expect.objectContaining({coachId:'coach-1',name:'Fixture Coach'})]);expect(result.text).toContain('These are eligible published Coaches');expect(result.text).not.toContain('No eligible');}
 finally{directory.mockRestore();}
});

it.each(['anyone who can train me?','who can I train with next week?','available coach next week','有人可以指导我吗？','Siapa boleh melatih saya?'])('uses model-selected semantic search for %s without regex gate or raw history',async question=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const calendar=vi.spyOn(AssistantBookingTools.prototype,'calendar').mockResolvedValue({todayLocalDate:'2026-11-27',timeZone:'Asia/Kuala_Lumpur'});
 const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockResolvedValue({schemaVersion:1,localDate:'2026-11-30',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60,expiresAtMillis:Date.now()+300000,truncated:false,items:[{coachId:'coach',name:'Fixture Coach',branchId:'branch',branchName:'Central',startAtMillis:Date.now()+86400000,endAtMillis:Date.now()+90000000,startLabel:'10:00',endLabel:'11:00',amountMinor:10000,currency:'MYR'}]});
 const nextWeek=question.includes('next week');
 const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'search_coach_availability',args:{when:nextWeek?'next_week':'upcoming'}}}]}}]})});
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:question,history:[{role:'user',text:'PRIVATE_HISTORY'}]}),{db:f.db,apiKey:'fixture',fetcher});
 expect(result.coachAvailability.localDate).toBe('2026-11-30');expect(result.coachSuggestions).toBeUndefined();expect(fetcher).toHaveBeenCalledOnce();
 expect(slots).toHaveBeenCalledWith(expect.objectContaining(nextWeek?{upcoming:true,searchFromLocalDate:'2026-11-30'}:{upcoming:true}));
 const payload=fetcher.mock.calls[0][1].body;expect(payload).toContain('2026-11-27');expect(payload).not.toContain('PRIVATE_HISTORY');}
 finally{slots.mockRestore();calendar.mockRestore();}
});
it('does not silently search every Coach for an absent or expired same-Coach selection',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches');
 const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'search_coach_availability',args:{when:'monday',useCurrentCoach:true}}}]}}]})});
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'that coach, Monday instead?',bookingContext:{coachId:'old',localDate:'2026-11-27',durationMinutes:60,expiresAtMillis:Date.now()-1000}}),{db:f.db,apiKey:'fixture',fetcher});
 expect(result.text).toContain('Which Coach');expect(result.coachAvailability).toBeUndefined();expect(slots).not.toHaveBeenCalled();}
 finally{slots.mockRestore();}
});
it('preserves an explicitly revalidated Coach selection for a semantic weekday follow-up',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const calendar=vi.spyOn(AssistantBookingTools.prototype,'calendar').mockResolvedValue({todayLocalDate:'2026-11-27',timeZone:'Asia/Kuala_Lumpur'});
 const read=vi.spyOn(AssistantBookingTools.prototype,'execute').mockResolvedValue({coachId:'selected',localDate:'2026-11-27',items:[]});
 const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockResolvedValue({schemaVersion:1,localDate:'2026-11-30',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60,expiresAtMillis:Date.now()+300000,truncated:false,items:[]});
 const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'search_coach_availability',args:{when:'monday',useCurrentCoach:true}}}]}}]})});
 try{await fitnessAssistantHandler(f.request({action:'reply',text:'that coach, Monday instead?',bookingContext:{coachId:'selected',localDate:'2026-11-27',durationMinutes:60,expiresAtMillis:Date.now()+60000}}),{db:f.db,apiKey:'fixture',fetcher});
 expect(read).toHaveBeenCalledWith('get_coaching_options',expect.objectContaining({coachId:'selected'}));expect(slots).toHaveBeenCalledWith(expect.objectContaining({localDate:'2026-11-30',coachId:'selected'}));}
 finally{slots.mockRestore();read.mockRestore();calendar.mockRestore();}
});

it('does not turn an unknown named branch into an all-branch availability search',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches');
 const fetcher=vi.fn().mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'search_coach_availability',args:{when:'upcoming',branchName:'Unknown branch'}}}]}}]})});
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'Could someone train me at Unknown branch?'}),{db:f.db,apiKey:'fixture',fetcher});expect(result.text).toContain('could not identify');expect(slots).not.toHaveBeenCalled();expect(result.coachAvailability).toBeUndefined();}
 finally{slots.mockRestore();}
});
it('lets the model continue from Coach directory discovery to verified semantic availability',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const calendar=vi.spyOn(AssistantBookingTools.prototype,'calendar').mockResolvedValue({todayLocalDate:'2026-11-27',timeZone:'Asia/Kuala_Lumpur'});
 const read=vi.spyOn(AssistantBookingTools.prototype,'execute').mockResolvedValue({items:[{coachId:'coach',name:'Fixture Coach',branchName:'Central',amountMinor:10000}]});
 const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockResolvedValue({schemaVersion:1,localDate:'2026-11-30',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60,expiresAtMillis:Date.now()+300000,truncated:false,items:[]});
 const fetcher=vi.fn().mockResolvedValueOnce({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'list_coaches',args:{}}}]}}]})}).mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'search_coach_availability',args:{when:'monday',coachName:'Fixture Coach'}}}]}}]})});
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'Who could guide me on Monday?'}),{db:f.db,apiKey:'fixture',fetcher});expect(fetcher).toHaveBeenCalledTimes(2);expect(slots).toHaveBeenCalledWith(expect.objectContaining({localDate:'2026-11-30',coachName:'Fixture Coach'}));expect(result.text).toContain('No bookable');expect(result.coachSuggestions).toBeUndefined();}
 finally{slots.mockRestore();read.mockRestore();calendar.mockRestore();}
});

it.each([false,true])('reports membership access clearly without a misleading empty Coach card (unverified=%s)',async unverified=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools,AssistantMembershipRequiredError}=await import('../src/modules/chatbot/assistant-booking-tools');
 const read=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockRejectedValue(new AssistantMembershipRequiredError(unverified));
 try{const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'available coach'}),{db:f.db,fetcher:vi.fn()});expect(result.coachAvailability).toBeUndefined();expect(result.coachSuggestions).toBeUndefined();expect(result.sources).toEqual(['membership_access']);expect(result.text).toContain(unverified?'record needs verification':'active Basic or Premium');expect(result.text).not.toContain('0 eligible');}
 finally{read.mockRestore();}
});

it('issues revalidatable Coach context only for a single complete directory result',async()=>{
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const calendar=vi.spyOn(AssistantBookingTools.prototype,'calendar').mockResolvedValue({todayLocalDate:'2026-11-28',timeZone:'Asia/Kuala_Lumpur'});
 const read=vi.spyOn(AssistantBookingTools.prototype,'execute');
 try{for(const coachCount of [1,2]){const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};read.mockResolvedValue({items:Array.from({length:coachCount},(_,i)=>({coachId:`coach-${i}`,name:`Coach ${i}`,branchName:'Central',amountMinor:10000}))});
 const fetcher=vi.fn().mockResolvedValueOnce({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'list_coaches',args:{}}}]}}]})}).mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{text:'Directory checked.'}]}}]})});
 const result:any=await fitnessAssistantHandler(f.request({action:'reply',text:'Find a coach'}),{db:f.db,apiKey:'fixture',fetcher});
 if(coachCount===1)expect(result.bookingContext).toMatchObject({coachId:'coach-0',localDate:'2026-11-28',durationMinutes:60});else expect(result.bookingContext).toBeUndefined();}}
 finally{calendar.mockRestore();read.mockRestore();}
});

it('carries a single directory Coach into which date and returns verified upcoming dates after argument repair',async()=>{
 const f=fixture();f.records['orgs/g/members/u/chatbot/state']={acknowledgedRevision:2};
 const {AssistantBookingTools}=await import('../src/modules/chatbot/assistant-booking-tools');
 const read=vi.spyOn(AssistantBookingTools.prototype,'execute').mockImplementation(async name=>name==='list_coaches'?{items:[{coachId:'jackson',name:'Jackson',branchName:'GainPath 2',amountMinor:10000}]}:{coachId:'jackson',localDate:'2026-11-28',items:[]});
 const slots=vi.spyOn(AssistantBookingTools.prototype,'availableCoaches').mockResolvedValue({schemaVersion:1,localDate:'2026-11-30',timeZone:'Asia/Kuala_Lumpur',durationMinutes:60,expiresAtMillis:Date.now()+300000,truncated:false,items:[{coachId:'jackson',name:'Jackson',branchId:'branch',branchName:'Main Branch',startAtMillis:Date.now()+86400000,endAtMillis:Date.now()+90000000,startLabel:'09:00 GMT+8',endLabel:'10:00 GMT+8',amountMinor:10000,currency:'MYR'}]});
 const directory=vi.fn().mockResolvedValueOnce({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'list_coaches',args:{}}}]}}]})}).mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{text:'Jackson is listed.'}]}}]})});
 try{const first:any=await fitnessAssistantHandler(f.request({action:'reply',text:'Find a coach'}),{db:f.db,apiKey:'fixture',fetcher:directory});expect(first.bookingContext.coachId).toBe('jackson');
 const followup=vi.fn().mockResolvedValueOnce({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'get_coaching_options',args:{durationMinutes:60}}}]}}]})}).mockResolvedValue({ok:true,json:async()=>({candidates:[{content:{parts:[{functionCall:{name:'search_coach_availability',args:{when:'upcoming',useCurrentCoach:true}}}]}}]})});
 const second:any=await fitnessAssistantHandler(f.request({action:'reply',text:'which date',bookingContext:first.bookingContext}),{db:f.db,apiKey:'fixture',fetcher:followup});expect(second.coachAvailability.localDate).toBe('2026-11-30');expect(second.coachAvailability.items[0].name).toBe('Jackson');expect(slots).toHaveBeenCalledWith(expect.objectContaining({upcoming:true,coachId:'jackson'}));expect(followup).toHaveBeenCalledTimes(2);expect(second.coachSuggestions).toBeUndefined();}
 finally{read.mockRestore();slots.mockRestore();}
});
