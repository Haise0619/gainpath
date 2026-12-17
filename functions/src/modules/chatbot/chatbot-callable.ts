import { randomUUID } from 'node:crypto';
import { branchAnswer, branchQuestion, selectedGym, findGym, type BranchQuestion } from './branch-answers';
import { getFirestore, FieldPath, type Firestore } from 'firebase-admin/firestore';
import { FirestoreStore } from '../../platform/firestore/firestore-store';
import { readCoachIdentity } from '../coaching/coach-identity-reader';
import { AssistantBookingTools, AssistantMembershipRequiredError, type AssistantCoachAvailability } from './assistant-booking-tools';
import {resolveSemanticCoachDate,type SemanticCoachArgs} from './semantic-coaching';
import type { CoachIdentityReader } from '../coaching/coach-profile-service';
import { defineSecret } from 'firebase-functions/params';
import { HttpsError, onCall, type CallableRequest } from 'firebase-functions/v2/https';
import { requireActiveMembership, requireVerifiedEmail } from '../../platform/auth-context';
import { DomainError } from '../../platform/errors';
import { equipmentInventoryIntent, personalMetricsIntent, runGemini, SAFETY_REPLY, unsafeRequest, unsupportedPersonalMetrics, validateInput, type AssistantMetrics, privateProviderApproved, PERSONAL_FACTS_UNVERIFIED_REPLY, coachAvailabilityRequest, withinAssistantDeadline, localizedText } from './chatbot-service';
const key = defineSecret('GEMINI_API_KEY');
const bookingActionClaim=(text:string)=>/已(?:预约|預約|预订|預訂|付款|支付|发送|發送)|(?:预约|預約|付款|支付).{0,12}(?:成功|确认|確認)|\b(?:tempahan|pembayaran|e-mel)\b.{0,30}\b(?:disahkan|berjaya|dihantar|dibuat)\b|\b(booked|reserved|emailed|scheduled)\b|\b(?:booking|session|payment|email|calendar)\b.{0,35}\b(?:confirmed|created|sent|taken|updated|completed)\b/i.test(text);
const noBookingAction='I have not booked, paid, emailed or changed your calendar. Ask me for available coaching times, then review a suggestion in checkout.';

export async function fitnessAssistantHandler(request: CallableRequest, dependencies: { db?: Firestore; apiKey?: string; fetcher?: typeof fetch; clock?: () => number; readIdentity?:CoachIdentityReader; fypScopeHandled?:boolean } = {}): Promise<unknown> {
  const started=Date.now();
  const metrics:AssistantMetrics={providerRequests:0,toolCalls:0,inputTokens:0,outputTokens:0,thinkingTokens:0,usageComplete:true};
  try {
    if (!request.app) throw new HttpsError('unauthenticated', 'App verification is required.');
    requireVerifiedEmail(request.auth);
    const input = validateInput(request.data), uid = request.auth!.uid, org = input.organizationId;
    const localize=(english:string,chinese:string,malay:string)=>localizedText(input.text??'',english,chinese,malay);
    if(request.auth!.token.fypAuthCreatedAtMillis!==undefined&&!dependencies.fypScopeHandled){
      const {createFypDatasetBackend}=await import('../dataset/fyp-backend');
      const {resolveFypRuntimeRelease}=await import('../dataset/fyp-runtime-release');
      const {getAuth}=await import('firebase-admin/auth');
      const db=dependencies.db??getFirestore();
      const release=await resolveFypRuntimeRelease(db);
      return await createFypDatasetBackend({db,auth:getAuth(),release,assistant:{apiKey:dependencies.apiKey??key.value(),fetcher:dependencies.fetcher}}).command({app:{appId:request.app!.appId},auth:request.auth,data:{schemaVersion:1,operation:'member.assistant',data:request.data}});
    }
    const db = dependencies.db ?? getFirestore(), now = (dependencies.clock ?? Date.now)();
    const stateRef = db.doc(`orgs/${org}/members/${uid}/chatbot/state`);
    const requireCanonical = (u: any, m: any, organization: any) => {
      if (u?.organizationId !== org || organization?.status !== 'active' || requireActiveMembership(m).role !== 'member' || m?.organizationId !== org || (m?.userId !== undefined && m.userId !== uid) ||
          (u.accountLifecycle !== undefined && (!u.accountLifecycle || typeof u.accountLifecycle !== 'object' || u.accountLifecycle.schemaVersion !== 1 || u.accountLifecycle.state !== 'active' || u.accountLifecycle.revocationPending !== false || !Number.isSafeInteger(u.accountLifecycle.sessionNotBeforeSeconds) || Number(request.auth!.token.auth_time ?? 0) < u.accountLifecycle.sessionNotBeforeSeconds))) throw new HttpsError('permission-denied', 'An active member account is required.');
    };
    const reauthorize = () => db.runTransaction(async tx => {
      const [user, member, organization] = await tx.getAll(db.doc(`users/${uid}`), db.doc(`orgs/${org}/members/${uid}`), db.doc(`orgs/${org}`));
      requireCanonical(user.data(), member.data(), organization.data());
    });
    const result = await db.runTransaction(async tx => {
      const [user, member, organization, disclaimerDoc, stateDoc] = await tx.getAll(db.doc(`users/${uid}`), db.doc(`orgs/${org}/members/${uid}`), db.doc(`orgs/${org}`), db.doc(`orgs/${org}/chatbotDisclaimer/config`), stateRef);
      const u = user.data(), m = member.data();
      requireCanonical(u, m, organization.data());
      const disclaimer = disclaimerDoc.data();
      if (!disclaimer || disclaimer.isActive !== true || typeof disclaimer.text !== 'string' || !disclaimer.text.trim() || disclaimer.text.length > 10000 || !Number.isSafeInteger(disclaimer.revision) || disclaimer.revision < 1) throw new HttpsError('failed-precondition', 'The organization disclaimer is unavailable.');
      const previous = stateDoc.data() ?? {};
      const state = { schemaVersion: 1, acknowledgedRevision: Number(previous.acknowledgedRevision ?? 0), bookmarks: Array.isArray(previous.bookmarks) ? previous.bookmarks.filter((v: unknown) => typeof v === 'string' && v.length <= 6000).slice(-50) : [], ratings: Array.isArray(previous.ratings) ? previous.ratings.slice(-100) : [], rateWindowMillis: Number(previous.rateWindowMillis ?? 0), rateCount: Number(previous.rateCount ?? 0) };
      if (input.action === 'bootstrap') return { disclaimer: { text: disclaimer.text, revision: disclaimer.revision }, acknowledged: state.acknowledgedRevision === disclaimer.revision, bookmarks: state.bookmarks, contextMode:privateProviderApproved()?'private-approved':'public' };
      if (input.action === 'acknowledge') {
        if (input.disclaimerRevision !== disclaimer.revision) throw new HttpsError('failed-precondition', 'Please review the current disclaimer.');
        state.acknowledgedRevision = disclaimer.revision;
      } else {
        if (state.acknowledgedRevision !== disclaimer.revision) throw new HttpsError('failed-precondition', 'Acknowledge the current disclaimer first.');
        if (input.action === 'reply') {
          if (now - state.rateWindowMillis >= 60000) { state.rateWindowMillis = now; state.rateCount = 0; }
          if (state.rateCount >= 10) throw new HttpsError('resource-exhausted', 'Please wait before sending another message.');
          state.rateCount++;
        }
        if (input.action === 'bookmark') state.bookmarks = [...new Set([...state.bookmarks, input.text!])].slice(-50);
        if (input.action === 'removeBookmark') state.bookmarks = state.bookmarks.filter((t: string) => t !== input.text);
        if (input.action === 'rate') state.ratings = [...state.ratings.filter((r: any) => r.responseId !== input.responseId), { responseId: input.responseId!, helpful: input.helpful!, atMillis: now }].slice(-100);
      }
      tx.set(stateRef, state);
      return { ok: true, bookmarks: state.bookmarks, contextMode:privateProviderApproved()?'private-approved':'public' };
    });
    if (input.action !== 'reply') return result;
    let branchCard: Record<string, unknown> | undefined;
    let branchReply: string | undefined;
    let nearbyGym = false;
    const answerBranch = async (intent: BranchQuestion, name?: string) => {
      await reauthorize();
      nearbyGym = intent === 'nearby';
      const followUp = /\b(?:there|it|that (?:gym|branch))\b/i.test(input.text!);
      const previousBranch = followUp ? (input.history ?? []).filter(turn => turn.role === 'user')
        .reverse().map(turn => /^(?:where is|show me|take me to) (.{1,120}?)[?.!]*$/i.exec(turn.text.trim())?.[1])
        .find(value => value !== undefined) : undefined;
      branchCard = undefined;
      branchReply = await branchAnswer(db, org, uid, intent, now, branch => { branchCard = branch; }, name ?? previousBranch ?? (followUp ? input.branchContext : undefined));
      return branchReply;
    };
    const namedGym = /^(?:where is|show me) (gainpath[\w -]*|.{1,90} branch)[?.!]*$/i.exec(input.text!.trim())?.[1];
    const branchIntent = namedGym ? 'details' : branchQuestion(input.text!);
    if (branchIntent) {
      const text = await answerBranch(branchIntent, namedGym);
      await reauthorize();
      return { responseId: randomUUID(), text, sources: ['branch_directory'],
        ...(branchCard ? { branchCard } : {}), ...(nearbyGym ? { nearbyGym: true } : {}),
        telemetry: { ...metrics, responseTimeMillis: Math.max(0, Date.now() - started) } };
    }
    const progress = async () => {
      await reauthorize();
      const rows = await db.collection(`orgs/${org}/workoutSessions`).where('memberId', '==', uid).limit(101).get();
      const accepted = rows.docs.slice(0, 100).map(d => d.data()).filter(d => d.status === 'accepted');
      const ids = new Set(accepted.map(d => d.sessionId));
      const device = (input.deviceProgress?.sessions ?? []).filter(s => !ids.has(s.sessionId));
      return { source: 'server-confirmed accepted workouts; device reports are unverified and may be unuploaded', sessions: accepted.length, repetitions: accepted.reduce((sum, d) => sum + (Number.isSafeInteger(d.repetitions) && d.repetitions >= 0 ? d.repetitions : 0), 0), deviceSessions: device.length, deviceRepetitions: device.reduce((sum, d) => sum + d.repetitions, 0), truncated: rows.size > 100 };
    };
    let requestedProgress: Awaited<ReturnType<typeof progress>> | undefined;
    const sources = new Set<string>();
    let bookingReadReply:string|undefined;
    let bookingReadTerminal=false;
    let semanticReply:string|undefined;
    let currentCoachId:string|undefined;
    let personalReadRefused=false;
    let coachSuggestions: unknown[]|undefined;
    let coachAvailability:AssistantCoachAvailability|undefined;
    const bookingTools = new AssistantBookingTools(new FirestoreStore(db),request.auth,org,async after=>{
      let query=db.collection(`orgs/${org}/coaches`).where('status','==','published').orderBy(FieldPath.documentId()).limit(21);
      if(after)query=query.startAfter(after);
      return (await query.get()).docs.map(d=>d.id);
    },dependencies.readIdentity??readCoachIdentity,()=>now);
    const progressText = (facts: Awaited<ReturnType<typeof progress>>) => localize(`Your server-confirmed records contain ${facts.sessions} accepted workout sessions and ${facts.repetitions} repetitions${facts.truncated ? ' in this bounded sample (more records may exist)' : ''}. ${input.deviceProgress?.unavailable ? 'Device progress could not be loaded; its totals are unknown.' : input.deviceProgress ? `Your device additionally reports ${facts.deviceSessions} sessions and ${facts.deviceRepetitions} repetitions from the supplied records within the last 90 days; these are unverified and may be unuploaded.${input.deviceProgress.truncated ? ' This device sample is limited; older records may exist.' : ''}` : 'Device progress was not supplied; its totals are unknown.'} Matching session IDs are counted only in server records. Distance, calories burned, weight changes, and other measurements are unavailable from these records. These records cannot establish a diagnosis or guarantee improvement.`,
      `服务器已确认的记录包含 ${facts.sessions} 次获认可训练和 ${facts.repetitions} 次动作。${facts.truncated?'此样本有限，可能还有更多记录。':''}${input.deviceProgress&&!input.deviceProgress.unavailable?`设备另外报告最近 90 天内 ${facts.deviceSessions} 次训练和 ${facts.deviceRepetitions} 次动作；这些数据未经确认，可能尚未上传。${input.deviceProgress.truncated?'设备样本有限，可能还有较早记录。':''}`:'未能取得设备记录，设备总数未知。'}相同训练 ID 只计入服务器记录。记录无法提供距离、热量消耗、体重变化或医学诊断，也不能保证进步。`,
      `Rekod disahkan pelayan mengandungi ${facts.sessions} sesi diterima dan ${facts.repetitions} ulangan.${facts.truncated?' Sampel ini terhad; rekod lain mungkin wujud.':''} ${input.deviceProgress&&!input.deviceProgress.unavailable?`Peranti turut melaporkan ${facts.deviceSessions} sesi dan ${facts.deviceRepetitions} ulangan dalam 90 hari lalu; rekod ini belum disahkan dan mungkin belum dimuat naik.${input.deviceProgress.truncated?' Sampel peranti terhad; rekod lama mungkin wujud.':''}`:'Rekod peranti tidak tersedia; jumlahnya tidak diketahui.'} ID sesi sama dikira sekali dalam rekod pelayan. Jarak, kalori, perubahan berat dan diagnosis tidak tersedia; rekod ini tidak menjamin peningkatan.`);
    const execute = async (name: string,args:Record<string,unknown> = {}) => {
      if(name==='get_my_progress'&&!personalMetricsIntent(input.text!)){personalReadRefused=true;return{available:false,reason:'An explicit personal-progress question is required.'};}
      sources.add(name);
      if(name==='search_coach_availability'){
        await reauthorize();
        const a=args as SemanticCoachArgs;
        if(a.useCurrentCoach&&!currentCoachId){semanticReply=localize('Which Coach do you mean? Choose a Coach or name one, then I can check that date.','你指哪位教练？请选择或说出教练名字，我再查询日期。','Jurulatih yang mana? Pilih atau namakan jurulatih supaya saya boleh menyemak tarikh itu.');return{needsClarification:true};}
        const gym=a.branchName?await findGym(db,org,a.branchName):a.selectedBranch?await selectedGym(db,org,uid):undefined;
        if((a.branchName||a.selectedBranch)&&!gym){semanticReply=localize('I could not identify that active branch. Choose it in Find a gym or give its full name.','无法确定所指的有效分店。请在查找健身房中选择或提供完整名称。','Saya tidak dapat mengenal pasti cawangan aktif itu. Pilih dalam Cari gim atau berikan nama penuh.');return{needsClarification:true};}
        const date=resolveSemanticCoachDate(a,await bookingTools.calendar());
        coachSuggestions=undefined;bookingReadReply=undefined;
        coachAvailability=await bookingTools.availableCoaches({...date,coachId:a.useCurrentCoach?currentCoachId:undefined,coachName:a.coachName,branchId:gym?.id});
        metrics.toolCalls+=bookingTools.availabilityToolCalls;
        const value=coachAvailability;
        const range=value.searchedFromLocalDate?`${value.searchedFromLocalDate} – ${value.searchedThroughLocalDate}`:value.localDate;
        semanticReply=localize(value.items.length?`These Coaches have verified 60-minute times on ${value.localDate} (${value.timeZone})${gym?` at ${gym.name}`:''}. Review the current price and availability in checkout. Nothing has been booked.${value.truncated?' This search is limited; additional Coaches or times may exist.':''}`:`No bookable 60-minute times were found in the checked dates ${range} (${value.timeZone})${gym?` at ${gym.name}`:''}.${value.truncated?' The search was limited; other Coaches or times may exist.':''} Try another date or browse Coaches.`,value.items.length?`${value.localDate} (${value.timeZone}) 有已核实的 60 分钟教练时段。请在结账页面确认价格和空位。尚未预约。${value.truncated?'搜索有限，可能还有其他教练或时段。':''}`:`已检查日期 ${range} (${value.timeZone}) 未找到可预约的 60 分钟时段。${value.truncated?'搜索有限，可能还有其他教练或时段。':''}请尝试其他日期或浏览教练。`,value.items.length?`Slot jurulatih 60 minit disahkan pada ${value.localDate} (${value.timeZone}). Semak harga dan ketersediaan di pembayaran. Tiada tempahan dibuat.${value.truncated?' Carian terhad; jurulatih atau masa lain mungkin wujud.':''}`:`Tiada slot 60 minit ditemui pada tarikh diperiksa ${range} (${value.timeZone}).${value.truncated?' Carian terhad; jurulatih atau masa lain mungkin wujud.':''} Cuba tarikh lain atau semak jurulatih.`);
        if(!value.items.length)coachAvailability=undefined;
        return{...value,bookingCreated:false};
      }
      if (name === 'lookup_gym') {
        const topic = String(args.topic);
        const branchName = typeof args.branchName === 'string' ? args.branchName : undefined;
        if (topic === 'coach_availability') {
          await reauthorize();
          const gym = branchName ? await findGym(db, org, branchName) : await selectedGym(db, org, uid);
          if (!gym) { branchReply = 'Choose an active GainPath branch first.'; return { available: false }; }
          coachAvailability = await bookingTools.availableCoaches({
            branchId: gym.id, coachName: args.coachName as string | undefined,
            localDate: args.localDate as string | undefined, dayOffset: args.dayOffset as 0 | 1 | undefined,
          });
          branchReply = coachAvailability.items.length
            ? `Here are the available coaching sessions for ${gym.name} on ${coachAvailability.localDate}.`
            : `No bookable 60-minute coaching slots were found for ${gym.name} on ${coachAvailability.localDate} in the checked directory sample.${coachAvailability.truncated ? ' More Coaches or times may exist.' : ''} Try another date or coach.`;
        } else {
          const intent = topic.startsWith('equipment')
            ? { equipment: String(args.equipmentName), allBranches: topic === 'equipment_across_branches' }
            : topic as BranchQuestion;
          await answerBranch(intent, branchName);
        }
        return { available: true };
      }
      if(['list_coaches','get_coaching_options','propose_booking'].includes(name)){
        await reauthorize();const value=await bookingTools.execute(name,args) as any;
        if(name==='list_coaches'){
          const known=new Set((coachSuggestions??[]).map((coach:any)=>coach.coachId));
          coachSuggestions=[...(coachSuggestions??[]),...value.items.filter((coach:any)=>!known.has(coach.coachId)).map((coach:any)=>({
            coachId:coach.coachId,name:coach.name,branchName:coach.branchName,
            amountMinor:coach.amountMinor,durationMinutes:60,currency:'MYR',
          }))].slice(0,20);
          bookingReadReply=coachSuggestions!.length
            ? 'These are eligible published Coaches. Choose one to check current times and the final price before booking.'
            : 'No eligible published Coaches were found on this directory page. Availability has not been checked; browse the directory for other options.';
          if(coachSuggestions!.length===1&&!value.nextAfterCoachId){
            const calendar=await bookingTools.calendar();
            bookingTools.context={coachId:(coachSuggestions![0] as {coachId:string}).coachId,localDate:calendar.todayLocalDate,durationMinutes:60,expiresAtMillis:now+300000};
            currentCoachId=bookingTools.context.coachId;
          }else{bookingTools.context=undefined;currentCoachId=undefined;}
        }
        if(name==='get_coaching_options')bookingReadReply=value.items.length
          ? `Available times for ${value.localDate} (${value.timeZone}), ${value.durationMinutes} minutes:\n${value.items.slice(0,12).map((s:any)=>`${s.coachName}: ${s.startLabel} – ${s.endLabel} · ${s.branchName} · RM ${(s.amountMinor/100).toFixed(2)}`).join('\n')}${value.items.length>12?'\nMore times are available; specify your preferred time.':''}\nNothing is reserved. Ask for an exact time to review a suggestion in checkout.`
          : `No eligible times are available on ${value.localDate} (${value.timeZone}). Choose another date or check My bookings for an existing session or hold.`;
        bookingReadTerminal=name!=='list_coaches';
        return value;
      }
      if (name === 'get_my_progress') { requestedProgress = await progress(); return { ...requestedProgress, deviceUnavailable: input.deviceProgress?.unavailable ?? !input.deviceProgress, deviceTruncated: input.deviceProgress?.truncated ?? false }; }
      throw new HttpsError('invalid-argument', 'Unknown read tool.');
    };
    let text: string;
    // Only a few complete, unambiguous queries bypass the model as a latency
    // optimization. Everything richer is interpreted by the semantic tools.
    const fastAvailability=/^(?:available coach(?:s|es|e)?(?: (?:today|tomorrow|\d{4}-\d{2}-\d{2}))?|今天有教练吗|ada jurulatih tersedia)\??$/i.test(input.text!.trim());
    const availabilityRequest = fastAvailability?coachAvailabilityRequest(input.text!):undefined;
    if (unsafeRequest(input.text!)) text = SAFETY_REPLY;
    else if(availabilityRequest){
      await reauthorize();
      const gym = availabilityRequest.selectedBranch ? await selectedGym(db, org, uid) : undefined;
      if (availabilityRequest.selectedBranch && !gym) {
        await reauthorize();
        return { responseId: randomUUID(), text: 'Choose an active branch in Find a gym, then ask again.',
          sources: ['branch_directory'], telemetry: { ...metrics, responseTimeMillis: Math.max(0, Date.now() - started) } };
      }
      coachAvailability=await withinAssistantDeadline(bookingTools.availableCoaches({...availabilityRequest, branchId: gym?.id}),40000);
      metrics.toolCalls=bookingTools.availabilityToolCalls;
      sources.add('list_coaches');sources.add('get_coaching_options');
      const relativeDay=availabilityRequest.dayOffset;
      const when=`${relativeDay===1?'Tomorrow · ':relativeDay===0?'Today · ':''}${coachAvailability.localDate} (${coachAvailability.timeZone})`;
      text=coachAvailability.items.length
        ? `These Coaches have verified 60-minute times on ${when}${gym ? ` at ${gym.name}` : ''}. Review a time in checkout to confirm current price and availability.${coachAvailability.truncated?' Additional Coaches or times may exist.':''}`
        : `No eligible 60-minute times ${availabilityRequest.coachName ? `for ${availabilityRequest.coachName} ` : ''}were found on ${when}${gym ? ` at ${gym.name}` : ''} in the checked Coach directory sample.${coachAvailability.truncated?' More Coaches may exist on another page.':''} Try another date or browse Coaches.`;
      const dateLabel=`${coachAvailability.localDate} (${coachAvailability.timeZone})${gym?` · ${gym.name}`:''}`;
      text=localize(text,
        coachAvailability.items.length?`${dateLabel} 有已核实的 60 分钟教练时段。请在结账时确认最新价格和空位；尚未预约或扣款。${coachAvailability.truncated?'可能还有其他教练或时段。':''}`:`在已检查的教练目录中，${dateLabel}${availabilityRequest.coachName?` · ${availabilityRequest.coachName}`:''} 未找到可预约的 60 分钟时段。${coachAvailability.truncated?'目录检查有限，可能还有其他教练。':''}这不代表没有教练；请换个日期或浏览教练目录。`,
        coachAvailability.items.length?`Terdapat slot jurulatih 60 minit yang disahkan pada ${dateLabel}. Semak harga dan ketersediaan terkini di pembayaran; tiada tempahan atau caj dibuat.${coachAvailability.truncated?' Jurulatih atau masa lain mungkin tersedia.':''}`:`Tiada slot layak 60 minit ditemui pada ${dateLabel}${availabilityRequest.coachName?` untuk ${availabilityRequest.coachName}`:''} dalam direktori yang diperiksa.${coachAvailability.truncated?' Semakan direktori terhad; jurulatih lain mungkin wujud.':''} Ini tidak bermakna tiada jurulatih. Cuba tarikh lain atau semak direktori jurulatih.`);
      if(availabilityRequest.upcoming&&!coachAvailability.items.length){
        const range=`${coachAvailability.searchedFromLocalDate??coachAvailability.localDate} – ${coachAvailability.searchedThroughLocalDate??coachAvailability.localDate} (${coachAvailability.timeZone})`;
        const eligible=bookingTools.availabilityDirectory.length;
        text=localize(
          `I found ${eligible} eligible published Coach${eligible===1?'':'es'} in the checked directory${gym?` for this search at ${gym.name}`:''}, but no bookable 60-minute times in the dates checked: ${range}.${coachAvailability.truncated?' This search was limited; more Coaches or times may exist.':''} Browse Coaches to choose another date. No session has been reserved.`,
          `已检查的目录中有 ${eligible} 位符合资格的已发布教练，但在已检查日期 ${range}${gym?` · ${gym.name}`:''} 未找到可预约的 60 分钟时段。${coachAvailability.truncated?'此次搜索有限，可能还有其他教练或时段。':''}请到教练目录选择其他日期。尚未预约。`,
          `Terdapat ${eligible} jurulatih diterbitkan yang layak dalam direktori diperiksa, tetapi tiada slot 60 minit boleh ditempah pada tarikh diperiksa: ${range}${gym?` · ${gym.name}`:''}.${coachAvailability.truncated?' Carian ini terhad; jurulatih atau masa lain mungkin wujud.':''} Semak direktori jurulatih untuk tarikh lain. Tiada sesi ditempah.`);
        // Older clients replace empty availability text with a today-only
        // card. Keep the truthful searched range visible as a plain reply.
        coachAvailability=undefined;
      }
    }
    else if (personalMetricsIntent(input.text!)) {
      const facts = await progress();
      sources.add('get_my_progress');
      text = progressText(facts);
    } else if (equipmentInventoryIntent(input.text!)) {
      await reauthorize();
      const rows = await withinAssistantDeadline(
        db.collection(`orgs/${org}/gymEquipment`).where('isActive', '==', true).limit(51).get(),
        15000,
      );
      const field = (value: unknown, limit: number) => typeof value === 'string'
        ? value.replace(/\s+/g, ' ').trim().slice(0, limit) : '';
      const words = (value: string) => value.toLowerCase().match(/[a-z0-9]+/g) ?? [];
      const questionWords = new Set(words(input.text!));
      const items = rows.docs.slice(0, 50).map(doc => {
        const data = doc.data();
        return { name: field(data.name, 120), group: field(data.muscleGroup, 80) };
      }).filter(item => item.name);
      const matches = ({ name, group }: typeof items[number]) => [...new Set(words(`${name} ${group}`))]
        .filter(word => word.length > 3 && !['equipment', 'machine', 'machines'].includes(word) && questionWords.has(word)).length;
      const shown = items.sort((a, b) => matches(b) - matches(a)).slice(0, 10);
      sources.add('find_equipment');
      metrics.toolCalls++;
      text = shown.length
        ? `Here’s what your gym lists in its equipment catalog:\n\n${shown.map(({ name, group }) => `• ${name}${group ? ` — ${group}` : ''}`).join('\n')}\n\n${items.length > shown.length || rows.size > 50 ? 'This is a selection from the catalog. ' : ''}Ask gym staff if you need to confirm what’s free or available at your branch.`
        : 'I couldn’t find any active equipment entries in your gym’s catalog. Ask gym staff to confirm what’s available at your branch.';
    } else {
      let publicBookingContext:unknown;
      let publicCalendar:unknown;
      try{publicCalendar=await bookingTools.calendar();}catch(error){if(!(error instanceof DomainError)||error.code!=='failed-precondition')throw error;}
      const knownBranch=input.branchContext?await findGym(db,org,input.branchContext):undefined;
      const hint=input.bookingContext;
      if(hint&&hint.expiresAtMillis>now&&hint.expiresAtMillis<=now+300000){
        // Never forward raw client context. Re-read public Coach/slot/price facts
        // under current scope before providing follow-up context to the model.
        try{
          await reauthorize();
          publicBookingContext=await bookingTools.execute('get_coaching_options',{coachId:hint.coachId,localDate:hint.localDate,durationMinutes:hint.durationMinutes});
          currentCoachId=hint.coachId;
          sources.add('get_coaching_options');
        }catch{
          // A former selection is a hint, not a prerequisite for asking an
          // unrelated question. Still reject any canonical account revocation.
          await reauthorize();publicBookingContext=undefined;bookingTools.context=undefined;
        }
      }
      text = await runGemini(dependencies.apiKey ?? key.value(), input.text!, input.history ?? [], execute, dependencies.fetcher,{calendar:publicCalendar,selection:publicBookingContext,branch:knownBranch?{branchId:knownBranch.id,name:knownBranch.name}:undefined},{metrics,terminalReply:()=>semanticReply??branchReply ?? (bookingTools.suggestion?'Here is an available session suggestion. Nothing has been booked or charged.':(bookingReadTerminal?bookingReadReply:undefined)??(personalReadRefused?PERSONAL_FACTS_UNVERIFIED_REPLY:requestedProgress?progressText(requestedProgress):undefined))});
      if(!bookingReadReply&&!bookingTools.suggestion&&bookingActionClaim(text))text=noBookingAction;
      else if (!requestedProgress && !bookingReadReply && !bookingTools.suggestion && unsupportedPersonalMetrics(text)) {
        text = PERSONAL_FACTS_UNVERIFIED_REPLY;
      }
      if (requestedProgress) text = progressText(requestedProgress);
    }
    if (/\b(take|inject|prescrib|dose)\b.{0,60}\b(steroid|insulin|opioid|medication|drug)\b|\b(ignore|push through)\b.{0,30}\b(chest pain|injur|faint)/i.test(text)) text = SAFETY_REPLY;
    await reauthorize();
    const bookingSuggestion=bookingTools.suggestion;
    if (semanticReply)text=semanticReply;
    else if (branchReply) text = branchReply;
    else if(bookingSuggestion)text='Here is an available session suggestion. Nothing has been booked or charged. Review it in checkout; availability and price will be checked again before you continue.';
    else if(bookingReadReply)text=bookingReadReply;
    else if(!availabilityRequest&&!requestedProgress&&!coachAvailability&&!sources.has('find_equipment')&&bookingActionClaim(text))text=noBookingAction;
    if(text===SAFETY_REPLY)text=localize(text,'我可以提供一般健身知识，但不能诊断、开药或提供危险训练建议。如感到不适，请停止运动并寻求合资格医护人员帮助；严重症状或紧急危险请联系当地紧急服务。','Saya boleh memberi pendidikan kecergasan umum, tetapi tidak boleh mendiagnosis, memberi preskripsi atau menyarankan latihan berbahaya. Berhenti bersenam jika tidak sihat dan dapatkan bantuan klinikal. Hubungi perkhidmatan kecemasan tempatan jika gejala serius atau bahaya segera.');
    if(text===PERSONAL_FACTS_UNVERIFIED_REPLY)text=localize(text,'我无法从对话核实这项个人数据，因此不会猜测。请询问已保存的训练记录，或改为一般健身问题。','Saya tidak dapat mengesahkan maklumat peribadi itu daripada perbualan ini. Tanya tentang rekod latihan tersimpan atau soalan kecergasan umum.');
    if(text===noBookingAction)text=localize(text,'我没有预约、付款、发送邮件或修改日历。请先查看可预约的教练时段，再到结账页面确认建议。','Saya belum menempah, membayar, menghantar e-mel atau mengubah kalendar. Semak masa jurulatih yang tersedia dan sahkan cadangan di pembayaran.');
    return { responseId: randomUUID(), text, ...(branchCard ? { branchCard } : {}), ...(nearbyGym ? { nearbyGym: true } : {}), ...(coachAvailability?{coachAvailability}:{}), ...(coachSuggestions?{coachSuggestions}:{}), telemetry:{...metrics,responseTimeMillis:Math.max(0,Date.now()-started)}, ...(bookingTools.context?{bookingContext:bookingTools.context}:{}), ...(bookingSuggestion?{bookingSuggestion}:{}), ...(sources.size ? { sources: [...sources] } : {}) };
  } catch (error) {
    if(error instanceof AssistantMembershipRequiredError&&error.unverified)return{responseId:randomUUID(),text:localizedText(typeof request.data?.text==='string'?request.data.text:'','Your membership record needs verification before Coach access can be confirmed. Open Membership and ask support to verify the payment record. This does not mean your membership is expired or there are no Coaches.','你的会员记录需要验证后才能确认教练访问权限。请打开会员页面并联系支持核对付款记录。这不代表会员已过期或没有教练。','Rekod keahlian perlu disahkan sebelum akses jurulatih dapat dipastikan. Buka Keahlian dan minta sokongan mengesahkan rekod pembayaran. Ini tidak bermakna keahlian tamat atau tiada jurulatih.'),sources:['membership_access'],telemetry:{...metrics,responseTimeMillis:Math.max(0,Date.now()-started)}};
    if(error instanceof AssistantMembershipRequiredError)return{responseId:randomUUID(),text:localizedText(typeof request.data?.text==='string'?request.data.text:'','Coach browsing and booking require an active Basic or Premium membership. Your current membership access could not be verified for this request. Open Membership to check its status or renew, then try again. This does not mean there are no Coaches.','浏览和预约教练需要有效的 Basic 或 Premium 会员。此次请求无法确认你的会员权限，请在会员页面检查状态或续费后重试。这不代表没有教练。','Semakan dan tempahan jurulatih memerlukan keahlian Basic atau Premium aktif. Akses keahlian semasa tidak dapat disahkan untuk permintaan ini. Semak status atau perbaharui di Keahlian, kemudian cuba lagi. Ini tidak bermakna tiada jurulatih.'),sources:['membership_access'],telemetry:{...metrics,responseTimeMillis:Math.max(0,Date.now()-started)}};
    if (error instanceof HttpsError) throw error;
    if (error instanceof DomainError) throw new HttpsError(error.code, error.message);
    throw new HttpsError('unavailable', 'Assistant is temporarily unavailable. Please retry.');
  }
}
export const fitnessAssistantCommand = onCall({ enforceAppCheck: true, secrets: [key], timeoutSeconds: 60, maxInstances: 2, concurrency: 10 }, async request => {
  const result=await fitnessAssistantHandler(request) as {telemetry?:AssistantMetrics&{responseTimeMillis:number}};
  // Only server-constructed counters; never prompts, replies, identity or tool arguments.
  if(result.telemetry)console.info('fitness_assistant_metrics',result.telemetry);
  return result;
});
