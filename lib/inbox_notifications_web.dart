import 'dart:js_interop';

const inboxNotificationsAvailable = true;

@JS('passyNotificationPermission')
external JSString _permission();

String inboxNotificationPermission() => _permission().toDart;

@JS('passyRequestNotifications')
external JSPromise<JSString> _request();

@JS('passyNotifyInbox')
external JSPromise<JSAny?> _show(JSString message);

Future<String> requestInboxNotifications() async {
  try {
    return (await _request().toDart).toDart;
  } catch (_) {
    return 'error';
  }
}

Future<void> showInboxNotification(String message) async {
  try {
    await _show(message.toJS).toDart;
  } catch (_) {
    // The inbox badge remains available when browser notification delivery fails.
  }
}
