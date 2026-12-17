import {getStorage} from 'firebase-admin/storage';
import {DomainError} from '../../platform/errors';
import type {ChatMediaObjects} from './pair-chat-media';
type Bucket=ReturnType<ReturnType<typeof getStorage>['bucket']>;
const permitted=(path:string)=>/^orgs\/[A-Za-z0-9_-]+\/pairChatMedia(Staged|Published)\/[a-f0-9]{64}\/[a-f0-9]{64}$/.test(path);

export class FirebaseChatMediaObjects implements ChatMediaObjects {
  constructor(private readonly bucket:Bucket){}
  async read(path:string,limit:number){
    if(!permitted(path)||!path.includes('/pairChatMediaStaged/'))throw new DomainError('permission-denied','Invalid attachment path.');
    const [metadata]=await this.bucket.file(path).getMetadata();
    if(Number(metadata.size)!==limit||limit<=0||limit>50*1024*1024||!metadata.generation)throw new DomainError('invalid-argument','Upload size mismatch.');
    const [bytes]=await this.bucket.file(path,{generation:metadata.generation}).download({validation:'crc32c'});
    return{bytes,generation:String(metadata.generation)};
  }
  async publish(path:string,bytes:Buffer,mimeType:string,sourceHash:string){
    if(!permitted(path)||!path.includes('/pairChatMediaPublished/'))throw new DomainError('permission-denied','Invalid attachment path.');
    const file=this.bucket.file(path);
    try{
      await file.save(bytes,{resumable:false,validation:'crc32c',preconditionOpts:{ifGenerationMatch:0},metadata:{contentType:mimeType,cacheControl:'private, no-store, max-age=0',metadata:{sha256:sourceHash}}});
    }catch(error){
      if(Number((error as {code?:unknown}).code)!==412)throw error;
      const [metadata]=await file.getMetadata();
      if(metadata.metadata?.sha256!==sourceHash||metadata.contentType!==mimeType||Number(metadata.size)!==bytes.length||metadata.metadata?.firebaseStorageDownloadTokens)
        throw new DomainError('failed-precondition','Attachment object conflict.');
    }
  }
  async remove(path:string){
    if(!permitted(path))throw new DomainError('permission-denied','Invalid attachment path.');
    await this.bucket.file(path).delete({ignoreNotFound:true});
  }
}
