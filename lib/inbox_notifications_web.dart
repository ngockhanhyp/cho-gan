import 'dart:js_interop';
import 'error_report.dart';

const inboxNotificationsAvailable = true;

@JS('passyNotificationPermission')
external JSString _permission();

String inboxNotificationPermission() => _permission().toDart;

@JS('passyRequestNotifications')
external JSPromise<JSString> _request();

@JS('passyNotifyInbox')
external JSPromise<JSAny?> _show(JSString title, JSString body, JSString tag, JSString thread);

@JS('passyTakePendingThread')
external JSString _pendingThread();

@JS('passyPlayInboxSound')
external void _sound();

@JS('passySetInboxBadge')
external void _badge(JSNumber count);

@JS('passyPushSubscribe')
external JSPromise<JSString> _pushSubscribe(JSString key);

@JS('passyClearNotifications')
external JSPromise<JSAny?> _clear(JSString thread);

@JS('passyPushUnsubscribe')
external JSPromise<JSString> _pushUnsubscribe();

Future<String> requestInboxNotifications() async {
  try {
    return (await _request().toDart).toDart;
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_web:37');
    return 'error';
  }
}

Future<void> showInboxNotification(String message, {String title = 'Passy', String? thread}) async {
  try {
    await _show(title.toJS, message.toJS, (thread == null ? 'passy-inbox' : 'passy-thread-$thread').toJS, (thread ?? '').toJS).toDart;
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_web:45');
    // The inbox badge remains available when browser notification delivery fails.
  }
}

String? takePendingInboxThread() {
  try {
    final id = _pendingThread().toDart;
    return id.isEmpty ? null : id;
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_web:54');
    return null;
  }
}

void playInboxSound() {
  try {
    _sound();
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_web:62');}
}

void setInboxBadge(int count) {
  try {
    _badge(count.toJS);
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_web:68');}
}

/// Returns the browser push subscription as JSON, or null when push is unavailable.
Future<String?> subscribeInboxPush(String vapidKey) async {
  try {
    final json = (await _pushSubscribe(vapidKey.toJS).toDart).toDart;
    return json.isEmpty ? null : json;
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_web:76');
    return null;
  }
}

Future<String?> unsubscribeInboxPush() async {
  try {
    final endpoint = (await _pushUnsubscribe().toDart).toDart;
    return endpoint.isEmpty ? null : endpoint;
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_web:85');
    return null;
  }
}

Future<void> clearInboxNotifications(String thread) async {
  try {
    await _clear(thread.toJS).toDart;
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_notifications_web:93');}
}
