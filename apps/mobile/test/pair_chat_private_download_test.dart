import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/infrastructure/firebase/firebase_pair_chat_media_transfers.dart';
void main(){
 const attachment=PairChatAttachment(id:'photo',kind:'image',storagePath:'private',mimeType:'image/jpeg',byteLength:1048580,width:10,height:10);
 test('private range download assembles exact bytes and deletes temporary data',()async{
  final offsets=<int>[];
  final transfers=FirebasePairChatMediaTransfers(check:(){},downloadChunk:(a,offset)async{offsets.add(offset);return {'offset':offset,'totalBytes':a.byteLength,'bytes':base64Encode(List.filled(offset==0?1048576:4,17))};});
  final file=await transfers.download(attachment,(_){}).done;
  expect(await File(file.path).length(),attachment.byteLength);expect(offsets,[0,1048576]);await file.dispose();expect(await File(file.path).exists(),false);
 });
 test('account change during private download rejects the response',()async{
  var current=true;final transfers=FirebasePairChatMediaTransfers(check:(){if(!current)throw StateError('Account changed');},downloadChunk:(a,offset)async{current=false;return {'offset':offset,'totalBytes':a.byteLength,'bytes':''};});
  await expectLater(transfers.download(attachment,(_){}).done,throwsStateError);
 });
}
