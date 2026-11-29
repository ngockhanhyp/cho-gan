part of 'cloud_app.dart';

class InboxUpdates {
  InboxUpdates(this.home);
  final _Home home;
  Timer? timer;
  String? account;
  bool loading = false;
  SharedPreferences? prefs;
  Map<String, Map<String, dynamic>> latest = {};
  final read = <String, String>{};
  Map<String, String> meetingEvents = {};
  final readMeetings = <String, String>{};

  bool hasUnreadMeeting(dynamic id) => account == db.auth.currentUser?.id &&
      meetingEvents[id] != null && readMeetings[id] != meetingEvents[id];

  void markMeetingRead(String thread) {
    final event = meetingEvents[thread];
    if (event == null || account != db.auth.currentUser?.id) return;
    readMeetings[thread] = event;
    prefs?.setString('passy.meetings.$account.$thread', event);
    if (home.mounted) home.setState(() {});
  }

  void start() {
    load();
    timer = Timer.periodic(const Duration(seconds: 8), (_) => load());
  }

  void dispose() => timer?.cancel();

  String timestamp(Map<String, dynamic> thread) =>
      '${latest[thread['id']]?['created_at'] ?? thread['created_at'] ?? ''}';

  String? preview(Map<String, dynamic> thread) {
    final meeting = meetingEvents[thread['id']];
    if (meeting != null && hasUnreadMeeting(thread['id'])) {
      return meeting.endsWith(':accepted') ? 'Người mua đã đồng ý lịch hẹn' : 'Người bán đã gửi lịch hẹn';
    }
    final message = latest[thread['id']];
    if (message == null) return null;
    final prefix = message['sender_id'] == account ? tr('Bạn: ') : '';
    return "$prefix${message['body']}";
  }

  bool isUnread(dynamic id) => hasUnreadMeeting(id) || isUnreadMessage(id);

  bool isUnreadMessage(dynamic id) {
    final message = latest[id];
    return account == db.auth.currentUser?.id &&
        message != null && message['sender_id'] != account &&
        read[id] != message['id'];
  }

  int get unreadCount => {...latest.keys, ...meetingEvents.keys}.where(isUnread).length;

  void markRead(String thread) {
    final id = latest[thread]?['id'] as String?;
    if (id == null || account != db.auth.currentUser?.id || read[thread] == id) return;
    read[thread] = id;
    prefs?.setString('passy.inbox.$account.$thread', id);
    if (home.mounted) home.setState(() {});
  }

  Future<void> load() async {
    if (loading || !home.mounted) return;
    final uid = db.auth.currentUser?.id;
    if (uid == null) {
      if (account != null) {
        home.setState(() { account = null; latest = {}; meetingEvents = {}; read.clear(); readMeetings.clear(); });
      }
      return;
    }
    loading = true;
    try {
      prefs ??= await SharedPreferences.getInstance();
      final rows = await db.from('conversations')
          .select('id,buyer_id,seller_id,created_at,listings(title,price,image_path),messages(id,sender_id,body,created_at),appointments(id,proposer_id,status,meet_at,created_at)')
          .order('created_at', ascending: false, referencedTable: 'messages')
          .limit(1, referencedTable: 'messages')
          .order('created_at', ascending: false, referencedTable: 'appointments')
          .limit(1, referencedTable: 'appointments');
      if (!home.mounted || db.auth.currentUser?.id != uid) return;
      final previous = account == uid ? latest : null;
      final previousMeetings = account == uid ? meetingEvents : null;
      final nextMeetings = <String, String>{};
      if (account != uid) { read.clear(); readMeetings.clear(); }
      final next = <String, Map<String, dynamic>>{};
      for (final row in rows) {
        final id = row['id'] as String;
        final appointments = row['appointments'] as List;
        if (appointments.isNotEmpty) {
          final meeting = appointments.first;
          final status = meeting['status'];
          if ((status == 'proposed' && row['buyer_id'] == uid &&
                meeting['proposer_id'] == row['seller_id'] &&
                DateTime.parse(meeting['meet_at']).isAfter(DateTime.now())) ||
              (status == 'accepted' && row['seller_id'] == uid &&
                meeting['proposer_id'] == uid)) {
            nextMeetings[id] = '${meeting['id']}:$status';
          }
        }
        final savedMeeting = prefs?.getString('passy.meetings.$uid.$id');
        if (savedMeeting != null) readMeetings.putIfAbsent(id, () => savedMeeting);
        final messages = row['messages'] as List;
        if (messages.isNotEmpty) next[id] = Map<String, dynamic>.from(messages.first as Map);
        final saved = prefs?.getString('passy.inbox.$uid.$id');
        if (saved != null) read.putIfAbsent(id, () => saved);
      }
      home.setState(() {
        account = uid;
        latest = next;
        meetingEvents = nextMeetings;
        home.threads = rows.map((row) => {
          ...row,
          'listings': row['listings'] ?? {'title': 'Tin không còn hiển thị', 'image_path': '', 'price': 0},
        }).toList();
      });
      final meetingChanged = previousMeetings != null && nextMeetings.entries.any((entry) =>
          hasUnreadMeeting(entry.key) && previousMeetings[entry.key] != entry.value);
      final messageChanged = previous != null && next.entries.any((entry) =>
          isUnreadMessage(entry.key) && previous[entry.key]?['id'] != entry.value['id']);
      if (meetingChanged || messageChanged) {
        final message = meetingChanged ? 'Có cập nhật lịch hẹn trong Trò chuyện.' : 'Bạn có tin nhắn mới trong Trò chuyện.';
        if (ModalRoute.of(home.context)?.isCurrent ?? false) notice(home.context, message);
        await showInboxNotification(message);
      }
    } catch (_) {
      // Keep the last known inbox during a network interruption.
    } finally {
      loading = false;
    }
  }
}

class InboxNotificationButton extends StatefulWidget {
  const InboxNotificationButton({super.key});

  @override
  State<InboxNotificationButton> createState() => _InboxNotificationButton();
}

class _InboxNotificationButton extends State<InboxNotificationButton> {
  bool requesting = false;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      icon: const Icon(Icons.notifications_outlined),
      label: const Text('Bật thông báo tin nhắn và lịch hẹn'),
      onPressed: requesting ? null : () async {
        setState(() => requesting = true);
        final result = await requestInboxNotifications();
        if (!mounted) return;
        setState(() => requesting = false);
        notice(context, switch (result) {
          'granted' => 'Đã bật thông báo khi Passy đang mở.',
          'denied' => 'Thông báo đang bị chặn trong cài đặt trang của trình duyệt.',
          'default' => 'Bạn có thể bật thông báo sau trong mục Trò chuyện.',
          _ => 'Không bật được thông báo trên trình duyệt này.',
        });
      },
    ),
  );
}
