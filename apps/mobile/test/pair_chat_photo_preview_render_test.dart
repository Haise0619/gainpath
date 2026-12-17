import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/coaching/presentation/shared/pair_chat_media_preview.dart';
void main(){
 testWidgets('photo preview fits small display and enlarged caption',(tester)async{
  final font=FontLoader('Barlow')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Barlow-Regular.ttf').readAsBytesSync())));await font.load();
  tester.view.physicalSize=const Size(360,800);tester.view.devicePixelRatio=1;addTearDown(tester.view.reset);
  final file=File('../../build/chat-photo-flow-20261207/renders/fixture.png');
  await tester.runAsync(()async{await file.parent.create(recursive:true);final r=ui.PictureRecorder(),c=Canvas(r);c.drawRect(const Rect.fromLTWH(0,0,320,400),Paint()..color=const Color(0xffb8ded7));c.drawCircle(const Offset(160,160),80,Paint()..color=const Color(0xff2c756b));final picture=r.endRecording(),im=await picture.toImage(320,400),bytes=await im.toByteData(format:ui.ImageByteFormat.png);await file.writeAsBytes(bytes!.buffer.asUint8List());im.dispose();picture.dispose();});
  await tester.pumpWidget(const MaterialApp(home:Scaffold()));
  final photoFile=File(file.resolveSymbolicLinksSync());
  await tester.runAsync(() => precacheImage(FileImage(photoFile),tester.element(find.byType(Scaffold))));
  for(final scale in [1.0,2.0]){
   final key=GlobalKey();
   await tester.pumpWidget(RepaintBoundary(key:key,child:MaterialApp(debugShowCheckedModeBanner:false,theme:ThemeData(fontFamily:'Barlow'),builder:(c,child)=>MediaQuery(data:MediaQuery.of(c).copyWith(textScaler:TextScaler.linear(scale)),child:child!),home:PairChatMediaPreview(file:PairChatMediaSelection(path:photoFile.path,name:'fixture.png',mimeType:'image/png',byteLength:100),recipient:'Jackson',caption:'Please check my workout form.'))));
   await tester.pumpAndSettle();expect(tester.takeException(),isNull);expect(tester.widget<RawImage>(find.byType(RawImage)).image,isNotNull);expect(find.byTooltip('Send attachment'),findsOneWidget);
   final boundary=tester.renderObject<RenderRepaintBoundary>(find.byKey(key));await tester.runAsync(()async{final im=await boundary.toImage(),bytes=await im.toByteData(format:ui.ImageByteFormat.png);await File('../../build/chat-photo-flow-20261207/renders/preview-${scale.toInt()}x.png').writeAsBytes(bytes!.buffer.asUint8List());im.dispose();});
  }
  await tester.pumpWidget(const SizedBox());
 });
}
