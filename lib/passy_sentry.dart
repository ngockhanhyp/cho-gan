import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'error_report.dart';
import 'supabase_config.dart';

/// Sentry project bsh-hh/passy. A DSN only lets an app send events, so it is
/// public like the Supabase publishable key; a build can override it.
const passySentryDsn = String.fromEnvironment(
  'PASSY_SENTRY_DSN',
  defaultValue:
      'https://afa931cd45775e672ed1160f12148c77@o4512631555817472.ingest.us.sentry.io/4512631564599296',
);

/// Optional release name from the build, such as passy@1.1.1+3. Without it
/// Sentry uses the app's own name and version.
const _release = String.fromEnvironment('PASSY_SENTRY_RELEASE');

/// 'staging' for /test/ and non-main Android builds (they use passy-staging),
/// 'production' for passy.id.vn and the store app.
String get passySentryEnvironment =>
    passySupabaseUrl == stagingUrl ? 'staging' : 'production';

/// Starts Sentry, then runs the app. Debug runs and builds with an empty DSN
/// start the app without it.
Future<void> runPassyWithSentry(FutureOr<void> Function() appRunner) async {
  if (passySentryDsn.isEmpty || kDebugMode) {
    await appRunner();
    return;
  }
  final environment = passySentryEnvironment;
  await SentryFlutter.init((options) {
    options.dsn = passySentryDsn;
    options.environment = environment;
    if (_release.isNotEmpty) options.release = _release;
    // No IP address, user or request data; Passy adds none of its own either.
    options.sendDefaultPii = false;
    options.attachScreenshot = false;
    options.attachViewHierarchy = false;
    // A small share of page loads and navigations, to stay in the free quota.
    options.tracesSampleRate = environment == 'production' ? 0.05 : 0.2;
    options.beforeSend = (event, hint) => scrubPassySentryEvent(event);
    options.beforeBreadcrumb = (crumb, hint) => scrubPassyBreadcrumb(crumb);
  }, appRunner: () async {
    // Errors Passy recovered from go to Sentry too; uncaught ones Sentry
    // already captures itself, so they are not sent twice.
    passyErrorSink = (record) {
      if (record.uncaught || record.error == null) return;
      unawaited(Sentry.captureException(record.error, stackTrace: record.stackTrace,
          withScope: (scope) => scope.setTag('passy.context', record.context)));
    };
    await appRunner();
  });
}

/// Sends one test error from a staging page opened with ?sentry_test=1, so a
/// new setup can be checked from the browser. Does nothing elsewhere.
void sendPassySentryTestError(Uri entry) {
  if (!Sentry.isEnabled || passySentryEnvironment != 'staging') return;
  if (entry.queryParameters['sentry_test'] != '1') return;
  try {
    throw StateError('Passy Sentry test error from /test/');
  } catch (error, stack) {
    unawaited(Sentry.captureException(error, stackTrace: stack,
        withScope: (scope) => scope.setTag('passy.context', 'sentry_test')));
  }
}

String? _scrub(String? text) => text == null ? null : scrubPassyErrorText(text);

String _withoutQuery(String url) {
  final cut = url.indexOf(RegExp(r'[?#]'));
  return cut < 0 ? url : url.substring(0, cut);
}

/// Strips emails, phone numbers, query strings and user data from an event.
SentryEvent scrubPassySentryEvent(SentryEvent event) {
  event.user = null;
  event.request = null;
  event.serverName = null;
  final message = event.message;
  if (message != null) {
    event.message = SentryMessage(scrubPassyErrorText(message.formatted));
  }
  for (final exception in event.exceptions ?? const <SentryException>[]) {
    exception.value = _scrub(exception.value);
  }
  for (final crumb in event.breadcrumbs ?? const <Breadcrumb>[]) {
    scrubPassyBreadcrumb(crumb);
  }
  return event;
}

Breadcrumb? scrubPassyBreadcrumb(Breadcrumb? crumb) {
  final value = crumb;
  if (value == null) return null;
  value.message = _scrub(value.message);
  final data = value.data;
  if (data != null) {
    for (final key in data.keys.toList()) {
      final item = data[key];
      if (item is String) {
        data[key] = key == 'url' || key == 'from' || key == 'to'
            ? _withoutQuery(item)
            : scrubPassyErrorText(item);
      }
    }
  }
  return value;
}
