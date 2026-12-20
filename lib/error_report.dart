import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';

/// One error Passy noticed. Messages are trimmed and stripped of email
/// addresses and phone numbers before they are kept or handed to a sink.
class PassyErrorRecord {
  PassyErrorRecord(this.at, this.context, this.type, this.message, this.stack,
      {this.error, this.stackTrace});
  final DateTime at;
  final String context, type, message;
  final String? stack;

  /// The original error and stack, for an error-tracking sink. The tracker
  /// scrubs the text again before anything leaves the device.
  final Object? error;
  final StackTrace? stackTrace;

  /// Uncaught errors, which error trackers already capture on their own.
  bool get uncaught => context == 'flutter' || context == 'uncaught';

  @override
  String toString() => 'PassyError[$context] $type: $message';
}

/// Receives each error and forwards it to the error-tracking service
/// (Sentry, set up in passy_sentry.dart). Empty in tests and debug builds.
void Function(PassyErrorRecord record)? passyErrorSink;

/// The most recent errors, newest last, for diagnostics screens and tests.
final passyRecentErrors = <PassyErrorRecord>[];

final _email = RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+');
final _phone = RegExp(r'(\+?84|0)\d{8,10}');
final _seen = <String, DateTime>{};

String scrubPassyErrorText(String text) {
  final cleaned = text.replaceAll(_email, '<email>').replaceAll(_phone, '<phone>');
  return cleaned.length > 400 ? '${cleaned.substring(0, 400)}…' : cleaned;
}

/// Records an error that Passy recovered from, so it is no longer silent.
/// The same error from the same place is recorded at most once a minute.
void reportPassyError(Object error, [StackTrace? stack, String context = 'app']) {
  try {
    final type = error.runtimeType.toString();
    final message = scrubPassyErrorText(error.toString());
    final key = '$context|$type|$message';
    final now = DateTime.now();
    final last = _seen[key];
    if (last != null && now.difference(last) < const Duration(minutes: 1)) return;
    if (_seen.length > 200) _seen.clear();
    _seen[key] = now;
    final record = PassyErrorRecord(now, context, type, message,
        stack == null ? null : scrubPassyErrorText(stack.toString().split('\n').take(8).join('\n')),
        error: error, stackTrace: stack);
    passyRecentErrors.add(record);
    if (passyRecentErrors.length > 50) passyRecentErrors.removeAt(0);
    // Visible in the browser console and in Android logcat (tag flutter).
    debugPrint(record.toString());
    passyErrorSink?.call(record);
  } catch (_) {
    // Reporting must never break the app.
  }
}

/// Routes uncaught Flutter and platform errors to [reportPassyError] while
/// keeping Flutter's own handling.
void installPassyErrorHandlers() {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    reportPassyError(details.exception, details.stack, 'flutter');
    if (previous != null) {
      previous(details);
    } else {
      FlutterError.presentError(details);
    }
  };
  final platform = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    reportPassyError(error, stack, 'uncaught');
    return platform?.call(error, stack) ?? false;
  };
}

/// Runs [action] and records, instead of swallowing, any error it throws.
Future<T?> guardPassy<T>(Future<T> Function() action, String context) async {
  try {
    return await action();
  } catch (error, stack) {
    reportPassyError(error, stack, context);
    return null;
  }
}
