import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_identity/gainpath_identity.dart';

void main() {
  const policy = CredentialsPolicy();

  test(
      'registration bounds names and emails without restricting international names',
      () {
    CredentialErrors check(String name, String email) => policy.validate(
        name: name,
        email: email,
        password: 'password123',
        confirm: 'password123',
        registering: true);
    expect(check('王小明', 'member@example.com').isValid, isTrue);
    expect(check('a' * 120, 'member@example.com').name, isNull);
    expect(check('a' * 121, 'member@example.com').name, isNotNull);
    expect(check('Name\nOther', 'member@example.com').name, isNotNull);
    expect(check('Member', '${'a' * 250}@example.com').email, isNotNull);
  });

  test('valid sign-in credentials produce no errors', () {
    expect(
        policy.validate(email: 'a@b.co', password: 'demo1234').isValid, isTrue);
  });

  test('empty fields are reported', () {
    final e = policy.validate(email: '', password: '');
    expect(e.email, 'Enter your email address.');
    expect(e.password, 'Enter your password.');
  });

  test('malformed email is rejected', () {
    expect(policy.validate(email: 'not-an-email', password: 'x').email,
        'Enter a valid email address.');
  });

  test(
      'registration needs a name, an 8-char password and a matching confirmation',
      () {
    final e = policy.validate(
        email: 'a@b.co',
        password: 'short',
        confirm: 'other',
        registering: true);
    expect(e.name, 'Enter your full name.');
    expect(e.password, 'Use at least 8 characters.');
    expect(e.confirm, 'Passwords do not match.');
  });
}
