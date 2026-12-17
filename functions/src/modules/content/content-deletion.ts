import { DomainError } from '../../platform/errors';
import type { DocumentData, DocumentStore, TransactionPort } from '../../platform/firestore/store';
import { keyOf } from '../../platform/idempotency';
import { InputValidationError, requiredIdentifier } from '../../platform/validation';
import type { CatalogAuth } from './exercise-catalog';

const scanLimit = 250;

const records = (value: unknown): DocumentData[] => Array.isArray(value)
  ? value.filter((row): row is DocumentData => !!row && typeof row === 'object' && !Array.isArray(row))
  : [];

function countLabel(count: number, singular: string): string[] {
  return count ? [`${count} ${singular}${count === 1 ? '' : 's'}`] : [];
}

function referencesExercise(data: DocumentData, id: string): boolean {
  return records(data.exercises).some(exercise => exercise.exerciseId === id);
}

function referencesBlueprint(program: DocumentData, id: string): boolean {
  return records(program.days).some(day => {
    const snapshot = day.routineSnapshot as DocumentData | undefined;
    return day.routineId === `routine_${id}` || day.routineId === `routine_v2_${id}` || snapshot?.sourceBlueprintId === id;
  });
}

async function references(
  query: NonNullable<TransactionPort['queryDocuments']>, root: string, id: string, isExercise: boolean,
) {
  const scan = async (collection: string, field: string) => {
    const rows = await query(`${root}/${collection}`, { limit: scanLimit + 1, select: [field] });
    if (rows.length > scanLimit) {
      throw new DomainError('unavailable', 'The catalog is too large to verify every reference for permanent deletion. Use Archive to remove this item from new use.');
    }
    return rows;
  };
  const programs = Promise.all([scan('workoutProgramDrafts', 'program'), scan('workoutProgramVersions', 'program')]);
  if (!isExercise) {
    const [matching, programRows] = await Promise.all([
      query(`${root}/content`, { field: 'sourceBlueprintId', value: id, limit: 1, select: [] }),
      programs,
    ]);
    const blockers = [
      ...(matching.length ? ['routine publication history'] : []),
      ...countLabel(programRows.flat().filter(row => referencesBlueprint((row.program ?? {}) as DocumentData, id)).length, 'workout program record'),
    ];
    return blockers;
  }
  const [legacy, v2, publications, history, programRows] = await Promise.all([
    scan('routineBlueprints', 'days'), scan('routineBlueprintsV2', 'days'), scan('content', 'exercises'),
    query(`${root}/workoutSessions`, { field: 'exerciseId', value: id, limit: 1, select: [] }),
    programs,
  ]);
  return [
    ...countLabel([...legacy, ...v2].filter(row => records(row.days).some(day => referencesExercise(day, id))).length, 'routine template record'),
    ...countLabel(publications.filter(row => referencesExercise(row, id)).length, 'routine publication'),
    ...countLabel(programRows.flat().filter(row => records((row.program as DocumentData | undefined)?.days)
      .some(day => referencesExercise((day.routineSnapshot ?? {}) as DocumentData, id))).length, 'workout program record'),
    ...(history.length ? ['workout history'] : []),
  ];
}

export async function deleteCatalogContent(
  store: DocumentStore, auth: CatalogAuth, data: DocumentData,
  authorize: (tx: TransactionPort, auth: CatalogAuth, org: string) => Promise<void>,
  freshAuth?: (auth: CatalogAuth) => Promise<void>,
): Promise<DocumentData> {
  const fields = ['schemaVersion', 'action', 'organizationId', 'itemId', 'requestId', 'expectedRevision', 'expectedUpdatedAtMillis'];
  if (data.schemaVersion !== 1 || Object.keys(data).length !== fields.length
    || Object.keys(data).some(key => !fields.includes(key)) || !Number.isSafeInteger(data.expectedRevision)
    || Number(data.expectedRevision) < 0 || (data.expectedUpdatedAtMillis !== null
      && (!Number.isSafeInteger(data.expectedUpdatedAtMillis) || Number(data.expectedUpdatedAtMillis) <= 0))) {
    throw new InputValidationError('Reload the item before trying to delete it.');
  }
  const org = requiredIdentifier(data.organizationId, 'organizationId');
  const id = requiredIdentifier(data.itemId, 'itemId');
  const request = requiredIdentifier(data.requestId, 'requestId');
  const root = `orgs/${org}`, isExercise = data.action === 'deleteExercise';
  const name = isExercise ? 'exercise' : 'routine template';
  const receipt = `${root}/commandReceipts/${keyOf('deleteCatalogContent', auth.uid, request)}`;
  const fingerprint = keyOf(data.action, id, data.expectedRevision, data.expectedUpdatedAtMillis);
  await freshAuth?.(auth);
  return store.transact(async tx => {
    await authorize(tx, auth, org);
    if ((await tx.get(`${root}/members/${auth.uid}`))?.role !== 'admin') {
      throw new DomainError('permission-denied', 'Only an Admin can permanently delete this item.');
    }
    const prior = await tx.get(receipt);
    if (prior) {
      if (prior.fingerprint !== fingerprint) throw new DomainError('already-exists', 'This request was used for a different deletion. Refresh and try again.');
      return prior.result as DocumentData;
    }
    if (!tx.queryDocuments || !tx.delete) throw new DomainError('unavailable', 'References could not be checked. Refresh and try again.');
    const oldPath = `${root}/${isExercise ? 'exerciseVideos' : 'routineBlueprints'}/${id}`;
    const newPath = `${root}/routineBlueprintsV2/${id}`;
    const [old, upgraded] = await Promise.all([tx.get(oldPath), isExercise ? undefined : tx.get(newPath)]);
    const source = upgraded && (upgraded.archived !== true || !old || old.archived === true) ? upgraded : old;
    if (!source) throw new DomainError('not-found', `This ${name} has already been removed. Refresh the list.`);
    const timestamp = source.updatedAt as { toMillis?: () => number } | undefined;
    const millis = typeof timestamp?.toMillis === 'function' ? Math.floor(timestamp.toMillis()) : source.updatedAtMillis ?? null;
    if ((source.editRevision ?? 0) !== data.expectedRevision || millis !== data.expectedUpdatedAtMillis) {
      throw new DomainError('aborted', `This ${name} changed. Refresh the list and review the latest version before deleting.`);
    }
    const blockers = await references(tx.queryDocuments, root, id, isExercise);
    if (!isExercise && !blockers.includes('routine publication history')) {
      const publications = await Promise.all([tx.get(`${root}/content/routine_${id}`), tx.get(`${root}/content/routine_v2_${id}`)]);
      if (publications.some(Boolean)) blockers.unshift('routine publication history');
    }
    if (blockers.length) {
      const nextStep = source.archived === true
        ? 'Keep it archived so those records remain available.'
        : 'Use Archive to keep those records available.';
      throw new DomainError('failed-precondition', `This ${name} is linked to ${blockers.join(', ')}. ${nextStep}`);
    }
    if (old) tx.delete(oldPath);
    if (upgraded) tx.delete(newPath);
    const result = { schemaVersion: 1, deleted: true, itemId: id };
    tx.create(receipt, { schemaVersion: 1, actorId: auth.uid, itemId: id, action: data.action, fingerprint, result, createdAtMillis: Date.now() });
    return result;
  });
}
