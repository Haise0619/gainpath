import { expect, it } from 'vitest';
import { groupClasses, type ClassStore } from '../src/modules/group-classes/group-classes';
import { firestoreGroupClassStore } from '../src/modules/group-classes/group-classes-callable';
import type { Firestore } from 'firebase-admin/firestore';
import type { DocumentData } from '../src/platform/firestore/store';

it('applies every calendar constraint in Firestore before the class read limit', async () => {
  const operations: unknown[] = [];
  const query = {
    where: (...args: unknown[]) => { operations.push(args); return query; },
    orderBy: (...args: unknown[]) => { operations.push(['orderBy', ...args]); return query; },
    limit: (count: number) => { operations.push(['limit', count]); return query; },
  };
  const db = {
    collection: () => query,
    runTransaction: (work: (tx: unknown) => unknown) => work({ get: async () => ({ docs: [] }) }),
  } as unknown as Firestore;
  await firestoreGroupClassStore(db).transact(tx => tx.list('orgs/gym/groupClasses', {
    coachId: 'coach', branchId: 'east', startBeforeMillis: 200, endAfterMillis: 100,
  }));
  expect(operations).toEqual([
    ['coachId', '==', 'coach'], ['branchId', '==', 'east'],
    ['startAtMillis', '<', 200], ['endAtMillis', '>', 100],
    ['orderBy', 'startAtMillis'], ['orderBy', 'endAtMillis'], ['limit', 501],
  ]);
});

it('passes coach scope into the bounded class read and combines branch and date scope', async () => {
  const start = Date.parse('2026-12-04T00:00:00Z');
  const row = (coachId: string, branchId = 'east', at = start) => ({
    coachId, branchId, state: 'Published', startAtMillis: at,
    endAtMillis: at + 3600000, openAtMillis: start - 3600000,
    closeAtMillis: start + 3600000, capacity: 10, activeCount: 0,
  });
  const fixture: Record<string, DocumentData> = {
    'users/admin': { organizationId: 'gym' },
    'orgs/gym': { status: 'active' },
    'orgs/gym/members/admin': { organizationId: 'gym', role: 'admin', status: 'active', branchIds: [] },
  };
  const store: ClassStore = { transact: work => work({
    get: async path => fixture[path], create: () => {}, set: () => {}, remove: () => {},
    list: async (_path, filter) => {
      expect(filter).toEqual({ coachId: 'selected', branchId: 'east', startBeforeMillis: start + 86400000, endAfterMillis: start });
      const all = [
        ...Array.from({ length: 505 }, (_, i) => ({ id: `other-${i}`, data: row('other') })),
        ...Array.from({ length: 505 }, (_, i) => ({ id: `old-${i}`, data: row('selected', 'east', start - 86400000) })),
        { id: 'match', data: row('selected') },
        { id: 'west', data: row('selected', 'west') },
        { id: 'later', data: row('selected', 'east', start + 86400000) },
      ];
      return all.filter(r => r.data.coachId === filter?.coachId && r.data.branchId === filter?.branchId
        && r.data.startAtMillis < filter!.startBeforeMillis! && r.data.endAtMillis > filter!.endAfterMillis!).slice(0, 501);
    },
  }) };
  const result = await groupClasses(store, { uid: 'admin', token: { email_verified: true } }, {
    schemaVersion: 1, action: 'calendar', organizationId: 'gym', coachId: 'selected',
    branchId: 'east', startAtMillis: start, endAtMillis: start + 86400000,
  }, () => start);
  expect(result).toMatchObject({ classes: [{ id: 'match', coachId: 'selected' }] });
});
