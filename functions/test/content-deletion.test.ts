import { describe, expect, it } from 'vitest';
import { exerciseCatalog } from '../src/modules/content/exercise-catalog';
import { MemoryStore } from './memory-store';

const root = 'orgs/gym';
const auth = { uid: 'owner', token: { email_verified: true } };
const media = { verify: async () => { throw new Error('Unexpected media read'); } };

function setup(role = 'admin') {
  const store = new MemoryStore();
  store.documents.set('users/owner', { organizationId: 'gym', role });
  store.documents.set(root, { status: 'active' });
  store.documents.set(`${root}/members/owner`, { organizationId: 'gym', role, status: 'active', branchIds: [] });
  return store;
}

const exercise = `${root}/exerciseVideos/press`;
const draft = { schemaVersion: 1, editRevision: 2, updatedAtMillis: 1000, isActive: false };
const request = { schemaVersion: 1, action: 'deleteExercise', organizationId: 'gym', itemId: 'press', requestId: 'request-one', expectedRevision: 2, expectedUpdatedAtMillis: 1000 };
const routineRequest = { ...request, action: 'deleteRoutineTemplate', itemId: 'plan' };
const entries = [{ exerciseId: 'press' }, { exerciseId: 'press' }];

describe('Admin catalog deletion', () => {
  it('deletes an unreferenced exercise and retries without deleting a recreated item', async () => {
    const store = setup();
    store.documents.set(exercise, draft);
    const result = await exerciseCatalog(store, auth, request, { media });
    expect(result).toEqual({ schemaVersion: 1, deleted: true, itemId: 'press' });
    expect(store.documents.has(exercise)).toBe(false);
    store.documents.set(exercise, draft);
    expect(await exerciseCatalog(store, auth, request, { media })).toEqual(result);
    expect(store.documents.has(exercise)).toBe(true);
  });

  it('reports all dependency types and counts each template once', async () => {
    const store = setup();
    store.documents.set(exercise, draft);
    store.documents.set(`${root}/routineBlueprints/old`, { days: [{ exercises: entries }] });
    store.documents.set(`${root}/content/routine_v2_plan`, { exercises: entries });
    store.documents.set(`${root}/workoutProgramVersions/p_v1`, { program: { days: [{ routineSnapshot: { exercises: entries } }] } });
    store.documents.set(`${root}/workoutSessions/accepted`, { exerciseId: 'press' });
    await expect(exerciseCatalog(store, auth, request, { media })).rejects.toMatchObject({
      code: 'failed-precondition',
      message: expect.stringMatching(/1 routine template.*1 routine publication.*1 workout program.*workout history.*Archive/),
    });
    expect(store.documents.has(exercise)).toBe(true);
  });

  it('blocks deleting a routine that was published, including withdrawn content', async () => {
    const store = setup();
    store.documents.set(`${root}/routineBlueprintsV2/plan`, draft);
    store.documents.set(`${root}/content/old-routine`, { sourceBlueprintId: 'plan', status: 'archived' });
    await expect(exerciseCatalog(store, auth, routineRequest, { media })).rejects.toMatchObject({
      code: 'failed-precondition', message: expect.stringMatching(/publication.*Archive/),
    });
    expect(store.documents.has(`${root}/routineBlueprintsV2/plan`)).toBe(true);
  });

  it('deletes both versions of a migrated unused template in one transaction', async () => {
    const store = setup();
    const legacy = `${root}/routineBlueprints/plan`, upgraded = `${root}/routineBlueprintsV2/plan`;
    store.documents.set(legacy, { schemaVersion: 1, updatedAtMillis: 900 });
    store.documents.set(upgraded, { ...draft, schemaVersion: 2 });
    await exerciseCatalog(store, auth, routineRequest, { media });
    expect(store.documents.has(legacy)).toBe(false);
    expect(store.documents.has(upgraded)).toBe(false);
  });

  it('archives a migrated template without allowing its legacy row to reappear', async () => {
    const store = setup();
    const legacy = `${root}/routineBlueprints/plan`, upgraded = `${root}/routineBlueprintsV2/plan`;
    store.documents.set(legacy, { schemaVersion: 1, archived: false });
    store.documents.set(upgraded, { ...draft, schemaVersion: 2, archived: false });
    store.documents.set(`${root}/content/routine_v2_plan`, {sourceBlueprintId: 'plan', status: 'published', title: 'Keep history'});
    await exerciseCatalog(store, auth, {
      schemaVersion: 1, action: 'archiveBlueprintV2', organizationId: 'gym',
      blueprintId: 'plan', requestId: 'archive-one', expectedRevision: 2,
    }, { media });
    expect(store.documents.get(legacy)?.archived).toBe(true);
    expect(store.documents.get(upgraded)?.archived).toBe(true);
    expect(store.documents.get(`${root}/content/routine_v2_plan`)).toMatchObject({status: 'withdrawn', title: 'Keep history'});
  });

  it('rejects stale data and an author without Admin authority', async () => {
    const store = setup();
    store.documents.set(exercise, draft);
    await expect(exerciseCatalog(store, auth, { ...request, expectedUpdatedAtMillis: 900 }, { media })).rejects.toMatchObject({ code: 'aborted' });
    const staff = setup('staff');
    staff.documents.set(exercise, draft);
    await expect(exerciseCatalog(staff, auth, request, { media })).rejects.toMatchObject({ code: 'permission-denied' });
    expect(staff.documents.has(exercise)).toBe(true);
  });

  it('fails closed and explains the Archive option if references cannot be fully checked', async () => {
    const store = setup();
    store.documents.set(exercise, draft);
    for (let index = 0; index < 251; index++) store.documents.set(`${root}/routineBlueprints/template-${index}`, { days: [] });
    await expect(exerciseCatalog(store, auth, request, { media })).rejects.toMatchObject({
      code: 'unavailable', message: expect.stringMatching(/verify every reference.*Archive/),
    });
    expect(store.documents.has(exercise)).toBe(true);
  });
});
