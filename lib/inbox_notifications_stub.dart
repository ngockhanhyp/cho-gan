// Notifications outside the browser (the Android app): Firebase Cloud Messaging.
//
// The Firebase project is passed at build time with --dart-define, so no
// google-services.json is committed. Without those values the app simply has no
// notifications, as before. The device token is stored in the same
// push_subscriptions table as browser subscriptions, with the endpoint
// "fcm:<token>", and the send-push Edge Function delivers to both.
import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'error_report.dart';

const _apiKey = String.fromEnvironment('PASSY_FIREBASE_API_KEY');
const _appId = String.fromEnvironment('PASSY_FIREBASE_APP_ID');
const _senderId = String.fromEnvironment('PASSY_FIREBASE_SENDER_ID');
const _projectId = String.fromEnvironment('PASSY_FIREBASE_PROJECT_ID');

const inboxNotificationsAvailable =
    _apiKey != '' && _appId != '' && _senderId != '' && _projectId != '';

String _permission = 'default';
String? _pendingThread;
Future<FirebaseMessaging?>? _ready;

Future<FirebaseMessaging?> _messaging() => _ready ??= () async {
  if (!inboxNotificationsAvailable) return null;
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: _apiKey,
          appId: _appId,
          messagingSenderId: _senderId,
          projectId: _projectId,
        ),
      );
    }
    final messaging = FirebaseMessaging.instance;
    _permission = _status((await messaging.getNotificationSettings()).authorizationStatus);
    // A tap on a notification opens the conversation it is about.
    final first = await messaging.getInitialMessage();
    _remember(first);
    FirebaseMessaging.onMessageOpenedApp.listen(_remember);
    return messaging;
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_stub:46');
    return null;
  }
}();

void _remember(RemoteMessage? message) {
  final thread = message?.data['thread'];
  if (thread is String && thread.isNotEmpty) _pendingThread = thread;
}

String _status(AuthorizationStatus status) => switch (status) {
  AuthorizationStatus.authorized || AuthorizationStatus.provisional => 'granted',
  AuthorizationStatus.denied => 'denied',
  _ => 'default',
};

Future<String> requestInboxNotifications() async {
  final messaging = await _messaging();
  if (messaging == null) return 'unsupported';
  try {
    final settings = await messaging.requestPermission();
    return _permission = _status(settings.authorizationStatus);
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_stub:68');
    return 'error';
  }
}

/// While the app is open, new messages already show in the inbox and chat, so
/// no system notification is added on top (as in most chat apps).
Future<void> showInboxNotification(String message, {String title = 'Passy', String? thread}) async {}

String inboxNotificationPermission() {
  if (!inboxNotificationsAvailable) return 'unsupported';
  unawaited(_messaging());
  return _permission;
}

String? takePendingInboxThread() {
  if (inboxNotificationsAvailable) unawaited(_messaging());
  final thread = _pendingThread;
  _pendingThread = null;
  return thread;
}

void playInboxSound() {}
void setInboxBadge(int count) {}

/// Returns the device registration in the shape of a browser subscription.
Future<String?> subscribeInboxPush(String vapidKey) async {
  final messaging = await _messaging();
  if (messaging == null) return null;
  final token = await messaging.getToken();
  if (token == null || token.isEmpty) return null;
  return jsonEncode({
    'endpoint': 'fcm:$token',
    'keys': {'p256dh': 'fcm', 'auth': 'fcm'},
  });
}

Future<String?> unsubscribeInboxPush() async {
  final messaging = await _messaging();
  if (messaging == null) return null;
  final token = await messaging.getToken();
  await messaging.deleteToken();
  return token == null ? null : 'fcm:$token';
}

Future<void> clearInboxNotifications(String thread) async {}
