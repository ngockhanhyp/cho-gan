import 'package:cho_gan/error_report.dart';
import 'package:cho_gan/passy_sentry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('Sentry events lose emails, phone numbers, user data and query strings', () {
    final event = SentryEvent(
      message: SentryMessage('Lỗi cho an@example.com, gọi 0912345678'),
      exceptions: [SentryException(type: 'StateError', value: 'call 0912345678')],
      user: SentryUser(id: 'u1', email: 'an@example.com'),
      breadcrumbs: [
        Breadcrumb(message: 'mail an@example.com', data: {
          'url': 'https://x.supabase.co/rest/v1/listings?owner_id=eq.1',
          'note': 'phone 0987654321',
        }),
      ],
    );
    final out = scrubPassySentryEvent(event);
    expect(out.user, isNull);
    expect(out.message!.formatted, isNot(contains('an@example.com')));
    expect(out.message!.formatted, isNot(contains('0912345678')));
    expect(out.exceptions!.single.value, contains('<phone>'));
    final crumb = out.breadcrumbs!.single;
    expect(crumb.message, contains('<email>'));
    expect(crumb.data!['url'], 'https://x.supabase.co/rest/v1/listings');
    expect(crumb.data!['note'], contains('<phone>'));
  });

  test('A missing breadcrumb stays missing', () {
    expect(scrubPassyBreadcrumb(null), isNull);
  });

  test('Sentry environment matches the build target', () {
    const staging = bool.fromEnvironment('PASSY_STAGING');
    expect(passySentryEnvironment, staging ? 'staging' : 'production');
    if (staging) {
      const configured = String.fromEnvironment('PASSY_SENTRY_DSN');
      expect(passySentryDsn, stagingSentryDsn(configured));
    } else {
      expect(passySentryDsn, endsWith('/4512631564599296'));
    }
  });

  test('Staging rejects missing, malformed and production destinations', () {
    const host = 'https://example@o4512631555817472.ingest.us.sentry.io';
    const valid = '$host/4512649701294080';
    expect(stagingSentryDsn(valid), valid);
    expect(stagingSentryDsn(''), isEmpty);
    expect(stagingSentryDsn('invalid'), isEmpty);
    expect(stagingSentryDsn('$host/4512631564599296'), isEmpty);
  });

  test('Recovered errors keep the original error for Sentry; uncaught ones are marked', () {
    final seen = <PassyErrorRecord>[];
    passyErrorSink = seen.add;
    addTearDown(() => passyErrorSink = null);
    final error = StateError('sentry sink');
    reportPassyError(error, StackTrace.current, 'test:sink');
    reportPassyError(StateError('crash'), null, 'uncaught');
    expect(seen.first.error, same(error));
    expect(seen.first.stackTrace, isNotNull);
    expect(seen.first.uncaught, isFalse);
    expect(seen.last.uncaught, isTrue);
  });
}
