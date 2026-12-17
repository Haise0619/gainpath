import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/identity/presentation/member/member_legal_privacy_page.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('render member compliance gate and document review',
      (tester) async {
    tester.view.physicalSize = const Size(390 * 2.0, 844 * 2.0);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final repaintKey = GlobalKey();
    var accepted = <String>{};

    final docs = [
      {
        'kind': 'terms',
        'version': 'v1.0',
        'revision': 1,
        'text':
            'Welcome to GainPath. By using our fitness coaching and AI tracking features, you agree to follow our code of conduct, respect facility equipment, and adhere to booking reservation guidelines.',
        'acceptedVersion': null,
        'requiresConsent': true,
      },
      {
        'kind': 'privacy',
        'version': 'v1.0',
        'revision': 1,
        'text':
            'Your privacy is essential to us. GainPath processes pose tracking and workout metrics strictly on-device. Biometric joint coordinates are never sold or shared with unauthorized third parties.',
        'acceptedVersion': null,
        'requiresConsent': true,
      },
      {
        'kind': 'health',
        'version': 'v1.0',
        'revision': 1,
        'text':
            'Please consult a certified physician before starting any rigorous workout program. Stop exercising immediately and seek medical attention if you experience dizziness, pain, or shortness of breath.',
        'acceptedVersion': null,
        'requiresConsent': true,
      },
    ];

    Future<void> capture(String fileName) async {
      final outDir = Directory('build/member-ui-renders');
      final artifactDir = Directory(
          r'C:\Users\Ngzhe\.gemini\antigravity\brain\2e9bce9b-03ec-4533-aa97-83c6a91f9314');
      await tester.runAsync(() async {
        final boundary = repaintKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        final bytes = byteData!.buffer.asUint8List();

        final f1 = File('${outDir.path}/$fileName');
        await f1.parent.create(recursive: true);
        await f1.writeAsBytes(bytes);

        if (await artifactDir.exists()) {
          final f2 = File('${artifactDir.path}/$fileName');
          await f2.writeAsBytes(bytes);
        }
        image.dispose();
      });
    }

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFFFAF8FF),
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF6D28D9),
            primary: const Color(0xFF6D28D9),
          ),
          fontFamily: 'Roboto',
        ),
        builder: (context, child) => RepaintBoundary(
          key: repaintKey,
          child: child ?? const SizedBox(),
        ),
        home: MemberComplianceGate(
          call: (action, input) async {
            if (action == 'accept') {
              final d = (input['documents'] as List).first as Map;
              accepted.add(d['kind'] as String);
              return {'saved': true};
            }
            return {
              'documents': docs.map((d) {
                final kind = d['kind'] as String;
                final isAgreed = accepted.contains(kind);
                return {
                  ...d,
                  'acceptedVersion': isAgreed ? d['version'] : null,
                  'requiresConsent': !isAgreed,
                };
              }).toList(),
            };
          },
          child: const Scaffold(body: Center(child: Text('Member workspace'))),
          accountSettings: (_) => const Scaffold(),
          onSignOut: () {},
        ),
      ),
    );

    await tester.pumpAndSettle();

    // 1. Capture initial compliance gate with 3 action required policies
    expect(find.text('Review policies'), findsOneWidget);
    expect(find.text('Review and agree to continue'), findsOneWidget);
    expect(find.text('Terms & Conditions'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Health Disclaimer'), findsOneWidget);
    expect(find.text('3 required'), findsOneWidget);

    await capture('member_compliance_gate_initial_390.png');

    // 2. Open Privacy Policy document
    await tester.tap(find.text('Privacy Policy'));
    await tester.pumpAndSettle();

    expect(find.text('Document'), findsOneWidget);
    expect(find.text('v1.0'), findsWidgets);
    expect(find.widgetWithText(FilledButton, 'Confirm agreement'), findsOneWidget);

    await capture('member_compliance_document_review_390.png');

    // 3. Agree to Privacy Policy
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm agreement'));
    await tester.pumpAndSettle();

    // 4. Capture state with 1 agreed policy
    expect(find.text('2 required'), findsOneWidget);
    expect(find.text('1 of 3 policies agreed'), findsOneWidget);

    await capture('member_compliance_gate_progress_390.png');
  });
}
