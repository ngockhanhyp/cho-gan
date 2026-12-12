const inboxNotificationsAvailable = false;
Future<String> requestInboxNotifications() async => 'unsupported';
Future<void> showInboxNotification(String message, {String title = 'Passy', String? thread}) async {}

String inboxNotificationPermission() => 'unsupported';
String? takePendingInboxThread() => null;
void playInboxSound() {}
void setInboxBadge(int count) {}
Future<String?> subscribeInboxPush(String vapidKey) async => null;
Future<String?> unsubscribeInboxPush() async => null;
Future<void> clearInboxNotifications(String thread) async {}
