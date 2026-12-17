import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/shared/validation/admin_input_validation.dart';

void main() {
  test('required bounded text uses trimmed business limits', () {
    expect(AdminInputValidation.text('   ', 'Equipment name', 100),
        'Enter equipment name.');
    expect(AdminInputValidation.text(' ${'a' * 100} ', 'Equipment name', 100),
        isNull);
    expect(AdminInputValidation.text('a' * 101, 'Equipment name', 100),
        contains('100'));
  });
  test('optional reward image preserves HTTPS domain rules', () {
    for (final value in ['', 'https://example.com/image.png?token=x']) {
      expect(AdminInputValidation.rewardImage(value), isNull);
    }
    for (final value in [
      'http://example.com/x',
      'not a url',
      'https://user:pass@example.com/x',
      'https://example.com/a b'
    ]) {
      expect(AdminInputValidation.rewardImage(value), isNotNull);
    }
  });
  test('whole-number bounds distinguish invalid format from range', () {
    expect(AdminInputValidation.integer('1.5', 'Sets', 1, 50),
        contains('whole number'));
    expect(AdminInputValidation.integer('0', 'Sets', 1, 50), contains('1–50'));
    expect(AdminInputValidation.integer('50', 'Sets', 1, 50), isNull);
    expect(AdminInputValidation.integer('3600', 'Duration', 1, 3600), isNull);
    expect(AdminInputValidation.integer('0', 'Rest', 0, 600), isNull);
  });
}
