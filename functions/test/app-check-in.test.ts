import { beforeEach, it, expect } from 'vitest';
import { MemoryStore } from './memory-store';
import { appCheckInCommand, APP_CHECK_IN_POLICY } from '../src/modules/gamification/app-check-in-service';
const auth = { uid: 'member', token: { email_verified: true, auth_time: 100 } };
const input = { schemaVersion: 1, organizationId: 'gainpath', action: 'claim' };
let store: MemoryStore;
const at = (day: number, hour = 4) => Date.UTC(2026, 9, day, hour);
const claim = (time: number) => appCheckInCommand(store, auth, input, () => time);
beforeEach(() => { store = new MemoryStore(); store.documents.set('users/member', { organizationId: 'gainpath' }); store.documents.set('orgs/gainpath', { status: 'active' }); store.documents.set('orgs/gainpath/members/member', { organizationId: 'gainpath', userId: 'member', status: 'active', role: 'member', branchIds: [] }); });
it('app claim credits proposed base amount once with an immutable daily receipt', async () => { const first = await claim(at(26)); expect(first.awarded).toEqual(true); expect(first.snapshot.balance).toEqual(50); expect(first.snapshot.claimedToday).toEqual(true); expect(first.snapshot.currentStreak).toEqual(1); expect(first.snapshot.badges[0].unlockedAtMillis).toEqual(at(26)); const second = await claim(at(26, 12)); expect(second.awarded).toEqual(false); expect(second.snapshot.balance).toEqual(50); expect([...store.documents.keys()].filter(p => p.includes('/claims/'))).toHaveLength(1); expect(APP_CHECK_IN_POLICY.timezone).toBe('Asia/Kuala_Lumpur'); });
it('concurrent same-day claims share one credit across devices', async () => { const rows = await Promise.all([claim(at(26)), claim(at(26)), claim(at(26))]); expect(rows.filter(r => r.awarded)).toHaveLength(1); expect(rows.map(r => r.snapshot.balance)).toEqual([50, 50, 50]); });
it('uses Malaysia midnight with fresh claims on either side', async () => { await claim(Date.UTC(2026, 9, 25, 15, 59, 59)); const next = await claim(Date.UTC(2026, 9, 25, 16)); expect(next.awarded).toEqual(true); expect(next.snapshot.today).toEqual('2026-10-26'); expect(next.snapshot.balance).toEqual(100); expect(next.snapshot.currentStreak).toEqual(2); });
it('streak resets after missed day while longest and badges remain', async () => { for (let day = 20; day <= 26; day++)
    await claim(at(day)); const week = await appCheckInCommand(store, auth, { ...input, action: 'overview' }, () => at(26)); expect(week.snapshot.longestStreak).toEqual(7); expect(week.snapshot.badges.every(b => b.unlockedAtMillis !== null)).toEqual(true); const missed = await appCheckInCommand(store, auth, { ...input, action: 'overview' }, () => at(28)); expect(missed.snapshot.currentStreak).toEqual(0); const restart = await claim(at(28)); expect(restart.snapshot.currentStreak).toEqual(1); expect(restart.snapshot.longestStreak).toEqual(7); expect(restart.snapshot.balance).toEqual(400); });
it('preserves shared points and redemption metadata without Premium bonuses', async () => { store.documents.set('orgs/gainpath/rewardBalances/member', { schemaVersion: 1, organizationId: 'gainpath', memberId: 'member', points: 123, recentRedemptionIds: ['existing'], custom: 'preserve' }); const result = await claim(at(26)); expect(result.snapshot.balance).toEqual(173); expect(store.documents.get('orgs/gainpath/rewardBalances/member')).toMatchObject({ recentRedemptionIds: ['existing'], custom: 'preserve' }); expect([...store.documents.keys()].some(p => p.includes('rewardPolicies') || p.includes('rewardEvents') || p.includes('rewardItems'))).toEqual(false); });
it.each([{ points: 500 }, { memberId: 'other' }, { date: '2026-10-01' }, { action: 'award' }, { organizationId: 'other' }])('rejects caller-controlled earning or identity %j', async (change) => { await expect(appCheckInCommand(store, auth, { ...input, ...change }, () => at(26))).rejects.toBeDefined(); });
it.each([undefined, { uid: 'member', token: { email_verified: false, auth_time: 100 } }])('requires verified authenticated identity', async (actor) => { await expect(appCheckInCommand(store, actor, input, () => at(26))).rejects.toBeDefined(); });
it('rejects inactive member/org and stale lifecycle sessions', async () => { store.documents.set('users/member', { organizationId: 'gainpath', accountLifecycle: { schemaVersion: 1, state: 'active', revocationPending: false, sessionNotBeforeSeconds: 101 } }); await expect(claim(at(26))).rejects.toMatchObject({ code: 'permission-denied' }); });
it('malformed streak evidence cannot credit additional points',async()=>{await claim(at(26));const path='orgs/gainpath/appCheckInProfiles/member';store.documents.set(path,{...store.documents.get(path),badges:{}});await expect(claim(at(27))).rejects.toMatchObject({code:'failed-precondition'});expect(store.documents.get('orgs/gainpath/rewardBalances/member')?.points).toBe(50);});

it('returns zero remaining claim points immediately after the first committed claim and on duplicate retry',async()=>{
 const request={...input,includeClaimOffer:true};
 const first=await appCheckInCommand(store,auth,request,()=>at(26));
 expect(first).toMatchObject({awarded:true,snapshot:{claimedToday:true,availablePoints:0,balance:50,currentStreak:1,totalClaims:1}});
 const before=structuredClone([...store.documents]);
 const retry=await appCheckInCommand(store,auth,request,()=>at(26,12));
 expect(retry).toMatchObject({awarded:false,snapshot:{claimedToday:true,availablePoints:0,balance:50,currentStreak:1,totalClaims:1}});expect([...store.documents]).toEqual(before);
});
