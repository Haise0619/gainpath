import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

void main() {
  testWidgets(
      'class cover replaces image element when the filtered row changes',
      (tester) async {
    Future<void> show(String url) async {
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: GroupClassCover(url: url))));
      await tester.pump();
    }

    await show('https://example.invalid/strength.jpg');
    final first = tester.element(find.byType(Image));
    await show('https://example.invalid/yoga.jpg');
    final next = tester.element(find.byType(Image));
    expect(identical(first, next), isFalse);
    expect(tester.widget<Image>(find.byType(Image)).key,
        const ValueKey('https://example.invalid/yoga.jpg'));
    await show('https://example.invalid/strength.jpg');
    expect(tester.widget<Image>(find.byType(Image)).key,
        const ValueKey('https://example.invalid/strength.jpg'));
  });
}
