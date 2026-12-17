import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/shared/presentation/admin_page_heading.dart';
void main() {
  testWidgets('main headers use the exact Branch theme style rather than a font-name approximation', (tester) async {
    const heading = TextStyle(fontFamily: 'BranchThemeFont', fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.6);
    await tester.pumpWidget(MaterialApp(theme: ThemeData(textTheme: const TextTheme(headlineMedium: heading)), home: Builder(builder: (context) {
      expect(AdminPageHeadingStyle.title(context), Theme.of(context).textTheme.headlineMedium);
      expect(AdminPageHeadingStyle.title(context)?.fontFamily, 'BranchThemeFont');
      return const SizedBox();
    })));
  });
}
