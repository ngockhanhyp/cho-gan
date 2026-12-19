import 'package:cho_gan/error_report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Error text drops emails and phone numbers and stays short', () {
    final text = scrubPassyErrorText('Failed for an@example.com, call 0912345678 ${'x' * 600}');
    expect(text, isNot(contains('an@example.com')));
    expect(text, isNot(contains('0912345678')));
    expect(text, contains('<email>'));
    expect(text, contains('<phone>'));
    expect(text.length, lessThanOrEqualTo(401));
  });

  test('The same error from one place is recorded once a minute', () {
    final seen = <PassyErrorRecord>[];
    passyErrorSink = seen.add;
    addTearDown(() => passyErrorSink = null);
    reportPassyError(StateError('offline'), null, 'test:dedupe');
    reportPassyError(StateError('offline'), null, 'test:dedupe');
    reportPassyError(StateError('offline'), null, 'test:other');
    expect(seen.map((r) => r.context), ['test:dedupe', 'test:other']);
    expect(passyRecentErrors.last.message, contains('offline'));
  });
}
