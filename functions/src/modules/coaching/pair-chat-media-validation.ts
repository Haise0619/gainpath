import sharp from 'sharp';
import type { Movie } from 'mp4box/dist/mp4box.all.cjs';
const { createFile }: typeof import('mp4box/dist/mp4box.all.cjs') = require('mp4box');
import { DomainError } from '../../platform/errors';

export const CHAT_IMAGE_LIMIT = 10 * 1024 * 1024;
export const CHAT_VIDEO_LIMIT = 50 * 1024 * 1024;
export interface ValidatedChatMedia {
  kind: 'image' | 'video'; mimeType: string; bytes: Buffer;
  width: number; height: number; durationMillis?: number;
}
const invalid = () => new DomainError('invalid-argument', 'Choose a valid JPEG, PNG or WebP (10 MiB), or H.264 MP4 (50 MiB, up to 60 seconds).');

/** Bound box depth/count and sample-table allocations before invoking the parser. */
export function inspectChatMp4Structure(bytes: Buffer) {
  let count = 0;
  const media: {start: number; end: number}[] = [];
  const containers = new Set(['moov','trak','mdia','minf','stbl','edts','dinf','udta','meta']);
  let movie = false, brand = false;
  function walk(start: number, end: number, depth: number) {
    if (depth > 12) throw invalid();
    for (let at = start; at < end;) {
      if (++count > 4096 || at + 8 > end) throw invalid();
      let size = bytes.readUInt32BE(at), header = 8;
      const type = bytes.toString('ascii', at + 4, at + 8);
      if (size === 1) { if (at + 16 > end) throw invalid(); size = Number(bytes.readBigUInt64BE(at + 8)); header = 16; }
      if (size === 0) size = end - at;
      if (!Number.isSafeInteger(size) || size < header || at + size > end) throw invalid();
      const payload = at + header, finish = at + size;
      if (depth === 0 && type === 'ftyp') {
        if (brand || size < 16 || size > 256) throw invalid();
        const brands = bytes.toString('ascii', payload, finish);
        if (!/isom|iso[2-6]|mp4[12]|avc1/.test(brands)) throw invalid(); brand = true;
      }
      if (depth === 0 && type === 'moov') { if (movie || size > 2 * 1024 * 1024) throw invalid(); movie = true; }
      if (depth === 0 && type === 'mdat') media.push({start:payload,end:finish});
      if (['moof','mvex','senc','sinf','pssh','stz2'].includes(type)) throw invalid();
      // Full boxes: bound count fields before parser allocation/iteration.
      const offset = type === 'stsz' ? 8 : type === 'sgpd' ? 8 + (bytes[payload] >= 1 ? 4 : 0) + (bytes[payload] >= 2 ? 4 : 0)
        : type === 'sbgp' ? 8 + (bytes[payload] === 1 ? 4 : 0) : 4;
      if (['stts','ctts','stsc','stco','co64','stss','stsz','stsd','sbgp','sgpd','elst'].includes(type)) {
        if (payload + offset + 4 > finish || bytes.readUInt32BE(payload + offset) > (['stsd','elst'].includes(type) ? 4 : 20000)) throw invalid();
      }
      if (containers.has(type)) walk(payload + (type === 'meta' ? 4 : 0), finish, depth + 1);
      at = finish;
    }
  }
  walk(0, bytes.length, 0);
  if (!movie || !brand || !media.some(m => m.end > m.start)) throw invalid();
  return media;
}

export async function validateChatMedia(bytes: Buffer, declaredMime: string): Promise<ValidatedChatMedia> {
  const image = ['image/jpeg','image/png','image/webp'].includes(declaredMime);
  if ((!image && declaredMime !== 'video/mp4') || !bytes.length || bytes.length > (image ? CHAT_IMAGE_LIMIT : CHAT_VIDEO_LIMIT)) throw invalid();
  try {
    if (image) {
      const decoder = sharp(bytes, {limitInputPixels: 20000000, failOn:'warning'});
      const metadata = await decoder.metadata();
      if (`image/${metadata.format}` !== declaredMime || !metadata.width || !metadata.height || (metadata.pages ?? 1) !== 1) throw invalid();
      const normalized = await decoder.rotate().resize({width:2048,height:2048,fit:'inside',withoutEnlargement:true})
        .flatten({background:'#ffffff'}).jpeg({quality:85}).toBuffer({resolveWithObject:true});
      if (normalized.data.length > CHAT_IMAGE_LIMIT) throw invalid();
      return {kind:'image',mimeType:'image/jpeg',bytes:normalized.data,width:normalized.info.width,height:normalized.info.height};
    }
    const ranges = inspectChatMp4Structure(bytes), file = createFile();
    let info: Movie | undefined, error = false;
    file.onReady = value => { info = value; };
    file.onError = () => { error = true; };
    const buffer = bytes.buffer.slice(bytes.byteOffset,bytes.byteOffset+bytes.byteLength) as ArrayBuffer & {fileStart:number};
    buffer.fileStart = 0; file.appendBuffer(buffer); file.flush();
    if (error || !info || info.isFragmented || info.videoTracks.length !== 1 || info.audioTracks.length > 1 || info.tracks.length !== info.videoTracks.length + info.audioTracks.length) throw invalid();
    const video = info.videoTracks[0];
    if (!/^avc[13]\./.test(video.codec) || info.audioTracks.some(t => !/^mp4a\./.test(t.codec))) throw invalid();
    const width = video.video?.width, height = video.video?.height;
    if (!width || !height || width > 4096 || height > 4096 || width * height > 8294400) throw invalid();
    let duration = info.duration / info.timescale;
    for (const track of info.tracks) {
      const samples = file.getTrackSamplesInfo(track.id);
      if (!samples.length || samples.length > 20000 || samples.length !== track.nb_samples) throw invalid();
      let last = 0;
      for (const s of samples) {
        if (!Number.isSafeInteger(s.size) || s.size <= 0 || !Number.isSafeInteger(s.offset) || !ranges.some(r => s.offset >= r.start && s.offset + s.size <= r.end)
          || !Number.isFinite(s.duration) || s.duration <= 0 || !Number.isFinite(s.dts) || s.dts < last || s.timescale <= 0
          || !Number.isFinite(s.cts) || s.cts < 0) throw invalid();
        last = s.dts; duration = Math.max(duration,(s.dts+s.duration)/s.timescale,(s.cts+s.duration)/s.timescale);
      }
      const edits=(file.getTrackById(track.id) as unknown as {edts?:{elst?:{entries?:{segment_duration:number;media_time:number;media_rate_integer:number;media_rate_fraction:number}[]}}}).edts?.elst?.entries;
      if(edits){
        let editedDuration=0;
        if(edits.length>4)throw invalid();
        for(const edit of edits){
          if(!Number.isSafeInteger(edit.segment_duration)||edit.segment_duration<0||!Number.isSafeInteger(edit.media_time)||edit.media_time< -1
            ||edit.media_rate_integer!==1||edit.media_rate_fraction!==0)throw invalid();
          editedDuration+=edit.segment_duration/info.timescale;
        }
        duration=Math.max(duration,editedDuration);
      }
      duration = Math.max(duration,track.duration/track.timescale);
    }
    if (!Number.isFinite(duration) || duration <= 0 || duration > 60) throw invalid();
    return {kind:'video',mimeType:'video/mp4',bytes,width,height,durationMillis:Math.ceil(duration*1000)};
  } catch { throw invalid(); }
}
