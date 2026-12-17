import {DomainError} from './errors';
import type {LifecycleAuth} from '../modules/identity/member-account-lifecycle';

interface CurrentIdentity {
  uid: string; disabled: boolean; emailVerified: boolean; email?: string;
  tokensValidAfterTime?: string;
}
// Pure shared identity guard: importing it must not configure any callable.
export async function requireCurrentLifecycleIdentity(auth: LifecycleAuth | undefined,
  readIdentity: (uid: string) => Promise<CurrentIdentity>): Promise<LifecycleAuth> {
  if (!auth || auth.token.email_verified !== true || typeof auth.token.email !== 'string'
    || !Number.isSafeInteger(auth.token.auth_time)) throw new DomainError('unauthenticated', 'Sign in with your verified account.');
  let identity: CurrentIdentity;
  try { identity = await readIdentity(auth.uid); }
  catch (error) {
    if (error && typeof error === 'object' && 'code' in error && error.code === 'auth/user-not-found') {
      throw new DomainError('unauthenticated', 'Your account session changed. Sign in again.');
    }
    throw new DomainError('unavailable', 'Account verification is temporarily unavailable. Retry shortly.');
  }
  const validAfter = identity.tokensValidAfterTime === undefined ? 0 : Date.parse(identity.tokensValidAfterTime);
  if (identity.uid !== auth.uid || identity.disabled || !identity.emailVerified || identity.email !== auth.token.email
    || !Number.isFinite(validAfter) || Number(auth.token.auth_time) * 1000 < validAfter) {
    throw new DomainError('unauthenticated', 'Your account session changed. Sign in again.');
  }
  return auth;
}
