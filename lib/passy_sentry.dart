import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'error_report.dart';
import 'passy_navigation_observer.dart';
import 'supabase_config.dart';

/// Sentry project passy. A DSN only lets an app send events, so it is
/// public like the Supabase publishable key; a build can override it.
const _configuredDsn = String.fromEnvironment(
  'PASSY_SENTRY_DSN',
  defaultValue:
      'https://afa931cd45775e672ed1160f12148c77@o4512631555817472.ingest.us.sentry.io/4512631564599296',
);

// A manual staging build must never fall back to the production project.
String stagingSentryDsn(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'o4512631555817472.ingest.us.sentry.io' ||
      uri.path != '/4512649701294080' ||
      uri.userInfo.isEmpty) {
    return '';
  }
  return value;
}

String get passySentryDsn => passySentryEnvironment == 'staging'
    ? stagingSentryDsn(_configuredDsn)
    : _configuredDsn;

/// Optional release name from the build, such as passy@1.1.1+3. Without it
/// Sentry uses the app's own name and version.
const _release = String.fromEnvironment('PASSY_SENTRY_RELEASE');

/// 'staging' for /test/ and non-main Android builds (they use passy-staging),
/// 'production' for passy.id.vn and the store app.
String get passySentryEnvironment =>
    passySupabaseUrl == stagingUrl ? 'staging' : 'production';

/// Whether this build reports to Sentry (not in debug runs or with an empty DSN).
bool get passySentryActive => passySentryDsn.isNotEmpty && !kDebugMode;

/// Suppress a repeated handled error for one minute per app instance.
/// Crashes and events without a known recovery path always pass through.
class PassyErrorFilter {
  final _seen = <String, DateTime>{};

  bool accept(SentryEvent event, DateTime now) {
    final context = event.tags?['passy.context'];
    if (context == null || context == 'uncaught' ||
        event.level == SentryLevel.fatal || (event.exceptions?.any((e) => e.mechanism?.handled == false) ?? false)) {
      return true;
    }
    final exceptions = event.exceptions;
    if (exceptions == null || exceptions.isEmpty) return true;
    final error = exceptions.last;
    final value = error.value ?? '';
    if (RegExp(r'^(?:[^:]+: )?User denied Geolocation[.]?$', caseSensitive: false)
        .hasMatch(value)) return false;
    final key = '$context:${error.type}:$value';
    _seen.removeWhere((_, time) => now.difference(time).inSeconds >= 60);
    if (_seen.containsKey(key)) return false;
    if (_seen.length >= 64) _seen.remove(_seen.keys.first);
    _seen[key] = now;
    return true;
  }
}

/// Starts Sentry after the app is on screen. Errors Passy noticed before that
/// are kept in [passyRecentErrors] and sent once Sentry is ready.
Future<void> startPassySentry(Uri entry) async {
  if (!passySentryActive) return;
  final environment = passySentryEnvironment;
  try {
    await SentryFlutter.init((options) {
      options.dsn = passySentryDsn;
      options.environment = environment;
      if (_release.isNotEmpty) {
        options.release = _release;
        if (kIsWeb && environment == 'production') options.dist = 'web';
      }
      // No IP address, user or request data; Passy adds none of its own either.
      options.sendDefaultPii = false;
      options.attachScreenshot = false;
      options.attachViewHierarchy = false;
      // A small share of page loads and navigations, to stay in the free quota.
      options.tracesSampleRate = environment == 'production' ? 0.05 : 0.0;
      // Limit error loops per staging app launch. Quota is shared with production.
      final filter = PassyErrorFilter();
      var stagingEvents = 0;
      options.beforeSend = (event, hint) {
        final clean = scrubPassySentryEvent(event);
        if (!filter.accept(clean, DateTime.now())) return null;
        if (environment == 'staging' && stagingEvents++ >= 10) return null;
        return clean;
      };
      options.beforeBreadcrumb = (crumb, hint) => scrubPassyBreadcrumb(crumb);
    });
  } catch (error, stack) {
    reportPassyError(error, stack, 'sentry:init');
    return;
  }
  PassyNavigatorObserver.delegate = SentryNavigatorObserver();
  // Errors Passy recovered from go to Sentry too; uncaught ones Sentry
  // captures itself from now on, so they are not sent twice.
  passyErrorSink = (record) {
    if (record.uncaught || record.error == null) return;
    _sendToSentry(record);
  };
  // What happened while the first screen loaded, before Sentry was running.
  for (final record in List.of(passyRecentErrors)) {
    if (record.error != null) _sendToSentry(record);
  }
  sendPassySentryTestError(entry);
}

void _sendToSentry(PassyErrorRecord record) {
  unawaited(Sentry.captureException(record.error, stackTrace: record.stackTrace,
      withScope: (scope) => scope.setTag('passy.context', record.context)));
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
