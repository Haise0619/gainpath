import {expect,it,vi} from 'vitest';
vi.mock('firebase-functions/params',()=>({defineBoolean:()=>{throw Error('Unrelated lifecycle setting loaded by measurement release');}}));
it('loads the measurement endpoint without unrelated lifecycle configuration',async()=>{
  const module=await import('../src/modules/analytics/member-measurements-callable');
  expect(module.memberMeasurementsCommand).toBeTypeOf('function');
});
