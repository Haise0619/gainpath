import { expect, it } from 'vitest';
import { validateChatMedia,inspectChatMp4Structure } from '../src/modules/coaching/pair-chat-media-validation';
import sharp from 'sharp';
import { readFileSync } from 'node:fs';

it('rejects MIME-spoofed, empty and oversized media before parsing', async () => {
  await expect(validateChatMedia(Buffer.from('<script>bad</script>'), 'image/jpeg')).rejects.toMatchObject({ code: 'invalid-argument' });
  await expect(validateChatMedia(Buffer.alloc(0), 'video/mp4')).rejects.toMatchObject({ code: 'invalid-argument' });
  await expect(validateChatMedia(Buffer.alloc(10 * 1024 * 1024 + 1), 'image/png')).rejects.toMatchObject({ code: 'invalid-argument' });
  await expect(validateChatMedia(Buffer.from('bad'), 'image/svg+xml')).rejects.toMatchObject({ code: 'invalid-argument' });
});
it('bounds compact sample tables before a parser can allocate samples',()=>{
  const compact=Buffer.from(readFileSync('test/fixtures/chat-media/bee.mp4'));
  compact.write('stz2',compact.indexOf('stsz'),'ascii');
  expect(()=>inspectChatMp4Structure(compact)).toThrow();
});
it('rejects presentation timing beyond the 60-second limit',async()=>{
  const bytes=Buffer.from(readFileSync('test/fixtures/chat-media/bee.mp4'));
  const at=bytes.indexOf('ctts');expect(at).toBeGreaterThan(0);
  bytes.writeUInt32BE(90*30000,at+16);
  expect(await validateChatMedia(bytes,'video/mp4').then(()=> 'accepted',()=> 'rejected')).toBe('rejected');
});
it('rejects edit-list timing that expands or freezes the clip',async()=>{
  const bytes=Buffer.from(readFileSync('test/fixtures/chat-media/bee.mp4'));
  const at=bytes.indexOf('elst');expect(at).toBeGreaterThan(0);
  bytes.writeUInt32BE(1000000000,at+12);
  expect(await validateChatMedia(bytes,'video/mp4').then(()=> 'accepted',()=> 'rejected')).toBe('rejected');
});
it('decodes and normalizes images rather than trusting file names or metadata',async()=>{
  const bytes=await sharp({create:{width:8,height:6,channels:3,background:'#33aa88'}}).png().toBuffer();
  const result=await validateChatMedia(bytes,'image/png');
  expect(result).toMatchObject({kind:'image',mimeType:'image/jpeg',width:8,height:6});
  expect((await sharp(result.bytes).metadata()).format).toBe('jpeg');
  await expect(validateChatMedia(bytes,'image/jpeg')).rejects.toMatchObject({code:'invalid-argument'});
  await expect(validateChatMedia(bytes.subarray(0,bytes.length-15),'image/png')).rejects.toMatchObject({code:'invalid-argument'});
});
it('extracts actual MP4 track/sample duration and rejects truncated/oversized declarations',async()=>{
  const bytes=readFileSync('test/fixtures/chat-media/bee.mp4');
  const result=await validateChatMedia(bytes,'video/mp4');
  expect(result.kind).toBe('video');expect(result.durationMillis).toBeGreaterThan(0);expect(result.durationMillis).toBeLessThanOrEqual(60000);
  expect(result.width).toBeGreaterThan(0);
  await expect(validateChatMedia(bytes.subarray(0,bytes.length-100),'video/mp4')).rejects.toMatchObject({code:'invalid-argument'});
  const long=Buffer.from(bytes);
  for(const type of ['mvhd','mdhd'])for(let at=long.indexOf(type);at>=0;at=long.indexOf(type,at+4)){
    expect(long[at+4]).toBe(0);
    long.writeUInt32BE(Math.max(1,Math.floor(long.readUInt32BE(at+16)/100)),at+16);
  }
  await expect(validateChatMedia(long,'video/mp4')).rejects.toMatchObject({code:'invalid-argument'});
  const malicious=Buffer.from(bytes),table=malicious.indexOf('stts');malicious.writeUInt32BE(0x7fffffff,table+8);
  await expect(validateChatMedia(malicious,'video/mp4')).rejects.toMatchObject({code:'invalid-argument'});
});
