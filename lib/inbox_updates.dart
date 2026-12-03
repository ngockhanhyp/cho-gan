part of 'cloud_app.dart';

class InboxUpdates {
  InboxUpdates(this.home);
  final _Home home;
  Timer? timer;
  String? account;
  bool loading = false;
  bool checkingConsignments = false;
  bool checkingDonations = false;
  DateTime? lastDonationCheck;
  String? consignmentAccount;
  Map<dynamic, dynamic> consignmentStatus = {};
  SharedPreferences? prefs;
  Map<String, Map<String, dynamic>> latest = {};
  String? _lastInboxRows;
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
    if (home.mounted) {
      home.setState(() {});
      home.inboxRevision.value++;
    }
  }

  void start() {
    load();
    loadConsignmentUpdates();
    loadDonationUpdates();
    timer = Timer.periodic(const Duration(seconds: 8), (_) {
      load();
      loadConsignmentUpdates();
      loadDonationUpdates();
    });
  }

  void dispose() => timer?.cancel();

  Future<void> loadConsignmentUpdates() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) {
      consignmentAccount = null;
      consignmentStatus.clear();
      return;
    }
    if (checkingConsignments) return;
    checkingConsignments = true;
    try {
      final rows = await db.from('consignment_requests').select('id,status')
          .eq('owner_id', uid).order('created_at', ascending: false).limit(100);
      if (!home.mounted || db.auth.currentUser?.id != uid) return;
      final next = {for (final row in rows) row['id']: row['status']};
      final changes = next.entries.where((entry) =>
          consignmentAccount == uid && consignmentStatus.containsKey(entry.key) &&
          consignmentStatus[entry.key] != entry.value).toList();
      consignmentAccount = uid;
      consignmentStatus = next;
      if (changes.isEmpty) return;
      final message = changes.any((entry) => entry.value == 'accepted')
          ? 'Passy đã duyệt một yêu cầu ký gửi.'
          : 'Yêu cầu ký gửi của bạn có cập nhật.';
      if (ModalRoute.of(home.context)?.isCurrent ?? false) {
        ScaffoldMessenger.of(home.context).showSnackBar(SnackBar(
          content: Text(message),
          action: SnackBarAction(label: 'Xem', onPressed: () => home.exploreChapter(1)),
        ));
      }
      await showInboxNotification(message);
    } catch (_) {
      // Keep the previous snapshot if connectivity is interrupted.
    } finally {
      checkingConsignments = false;
    }
  }

  Future<void> loadDonationUpdates() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || !home.mounted || checkingDonations) return;
    final now = DateTime.now();
    if (lastDonationCheck case final DateTime last) {
      if (now.difference(last) < const Duration(seconds: 30)) return;
    }
    lastDonationCheck = now;
    checkingDonations = true;
    try {
      prefs ??= await SharedPreferences.getInstance();
      final event = await db.from('donation_events')
          .select('id,status,donation_requests!inner(donor_id)')
          .eq('donation_requests.donor_id', uid)
          .inFilter('status', ['dispatched', 'delivered'])
          .order('id', ascending: false)
          .limit(1)
          .maybeSingle();
      if (!home.mounted || db.auth.currentUser?.id != uid) return;
      final key = 'passy.donation.events.$uid';
      final previous = prefs?.getString(key);
      final current = '${event?['id'] ?? 0}';
      if (previous == current) return;
      await prefs?.setString(key, current);
      if (previous == null || event == null || !home.mounted ||
          db.auth.currentUser?.id != uid) return;
      final message = event['status'] == 'delivered'
          ? 'Một đóng góp của bạn đã được bàn giao.'
          : 'Hiện vật bạn góp có cập nhật lộ trình.';
      if (ModalRoute.of(home.context)?.isCurrent ?? false) {
        ScaffoldMessenger.of(home.context).showSnackBar(SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: 'Xem',
            onPressed: () => Navigator.pushNamed(home.context, '/donation'),
          ),
        ));
      }
      await showInboxNotification(message);
    } catch (_) {
      // Keep the previous event during schema rollout or connection loss.
    } finally {
      checkingDonations = false;
    }
  }

  String timestamp(Map<String, dynamic> thread) =>
      '${latest[thread['id']]?['created_at'] ?? thread['created_at'] ?? ''}';

  String? preview(Map<String, dynamic> thread) {
    final meeting = meetingEvents[thread['id']];
    if (meeting != null && hasUnreadMeeting(thread['id'])) {
      if (meeting.endsWith(':completed')) return 'Giao dịch đã hoàn tất';
      if (meeting.contains(':outcome:')) return 'Đã qua giờ hẹn · Cập nhật kết quả';
      return meeting.endsWith(':accepted') ? 'Người mua đã đồng ý lịch hẹn' : 'Người bán đã gửi lịch hẹn';
    }
    final message = latest[thread['id']];
    if (message == null) return null;
    final prefix = message['sender_id'] == account ? tr('Bạn: ') : '';
    return "$prefix${capitalizeOpening(message['body'] as String? ?? '')}";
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
    if (home.mounted) {
      home.setState(() {});
      home.inboxRevision.value++;
    }
  }

  Future<void> load() async {
    if (loading || !home.mounted) return;
    final uid = db.auth.currentUser?.id;
    if (uid == null) {
      if (account != null) {
        home.setState(() { account = null; _lastInboxRows = null; latest = {}; meetingEvents = {}; read.clear(); readMeetings.clear(); });
        home.inboxRevision.value++;
      }
      return;
    }
    loading = true;
    try {
      prefs ??= await SharedPreferences.getInstance();
      final rows = await db.from('conversations')
          .select('${_Home.inboxFields},messages(id,sender_id,body,created_at),appointments(id,proposer_id,status,meet_at,buyer_done,seller_done,created_at)')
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
                meeting['proposer_id'] == uid) ||
              status == 'completed' ||
              (status == 'accepted' && !DateTime.parse(meeting['meet_at']).isAfter(DateTime.now()))) {
            final event = status == 'accepted' && !DateTime.parse(meeting['meet_at']).isAfter(DateTime.now())
                ? 'outcome:${meeting['buyer_done']}:${meeting['seller_done']}' : status;
            nextMeetings[id] = '${meeting['id']}:$event';
          }
        }
        final savedMeeting = prefs?.getString('passy.meetings.$uid.$id');
        if (savedMeeting != null) readMeetings.putIfAbsent(id, () => savedMeeting);
        final messages = row['messages'] as List;
        if (messages.isNotEmpty) next[id] = Map<String, dynamic>.from(messages.first as Map);
        final saved = prefs?.getString('passy.inbox.$uid.$id');
        if (saved != null) read[id] = saved;
      }
      final snapshot = jsonEncode(rows);
      if (account == uid && snapshot == _lastInboxRows && mapEquals(meetingEvents, nextMeetings)) return;
      home.setState(() {
        account = uid;
        _lastInboxRows = snapshot;
        latest = next;
        meetingEvents = nextMeetings;
        home.threads = rows.map((row) => {
          ...row,
          'listings': row['listings'] ?? {'title': 'Tin không còn hiển thị', 'image_path': '', 'price': 0},
        }).toList();
      });
      home.inboxRevision.value++;
      final meetingChanged = previousMeetings != null && nextMeetings.entries.any((entry) =>
          hasUnreadMeeting(entry.key) && previousMeetings[entry.key] != entry.value);
      final messageChanged = previous != null && next.entries.any((entry) =>
          isUnreadMessage(entry.key) && previous[entry.key]?['id'] != entry.value['id']);
      if (meetingChanged || messageChanged) {
        final message = meetingChanged ? 'Có cập nhật lịch hẹn trong Trò chuyện.' : 'Bạn có tin nhắn mới trong Trò chuyện.';
        if (ModalRoute.of(home.context)?.isCurrent ?? false) {
          ScaffoldMessenger.of(home.context).showSnackBar(SnackBar(
            content: Text(message),
            action: SnackBarAction(label: 'Xem', onPressed: () => home.go(2)),
          ));
        }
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
      label: const Text('Bật thông báo Passy'),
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

extension FirstVisitLocation on _Home {
  Future<void> requestFirstVisitLocation() async {
    try {
      if (!mounted) return;
      final fix = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 18)),
      );
      if (!mounted) return;
      setState(() {
        firstVisitPosition = LatLng(fix.latitude, fix.longitude);
        nearbyPreviewRows = null;
      });
      unawaited(refreshNearbyPreview());
      final label = await suggestedMarketArea(fix.latitude, fix.longitude);
      if (mounted && label != null) setState(() => firstVisitArea = label);
    } catch (_) {
      // Visitors can continue nationwide and request location from the map later.
    }
  }

  Future<void> refreshNearbyPreview() async {
    final version = ++nearbyPreviewVersion;
    final point = firstVisitPosition ?? defaultAccountPlace(db.auth.currentUser)?.location.point;
    if (point == null) {
      if (mounted && nearbyPreviewRows != null) setState(() => nearbyPreviewRows = null);
      return;
    }
    try {
      final result = await db.rpc('nearby_market_listings', params: {
        'lat': point.latitude, 'lng': point.longitude, 'km': 10,
      });
      if (mounted && version == nearbyPreviewVersion) {
        setState(() => nearbyPreviewRows = List<Map<String, dynamic>>.from(result as List));
      }
    } catch (_) {
      if (mounted && version == nearbyPreviewVersion) setState(() => nearbyPreviewRows = null);
    }
  }
}

Future<void> offerPassyNotifications(BuildContext context, String reason) async {
  if (!inboxNotificationsAvailable || inboxNotificationPermission() != 'default') return;
  final account = db.auth.currentUser?.id;
  if (account == null) return;
  final prefs = await SharedPreferences.getInstance();
  final key = 'passy.notification_offer.$account';
  final last = prefs.getInt(key);
  final now = DateTime.now();
  if (!context.mounted || db.auth.currentUser?.id != account ||
      (last != null && now.millisecondsSinceEpoch - last < const Duration(days: 7).inMilliseconds)) return;
  await prefs.setInt(key, now.millisecondsSinceEpoch);
  if (!context.mounted || db.auth.currentUser?.id != account) return;
  await showDialog<void>(context: context, builder: (dialog) => AlertDialog(
    icon: const Icon(Icons.notifications_active_outlined),
    title: const Text('Bật thông báo Passy'),
    content: Text('$reason\n\nHiện thông báo hoạt động khi Passy đang mở.'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Để sau')),
      FilledButton(onPressed: () async {
        final result = await requestInboxNotifications();
        if (!dialog.mounted) return;
        Navigator.pop(dialog);
        if (context.mounted && result == 'granted') notice(context, 'Đã bật thông báo Passy.');
      }, child: const Text('Bật thông báo')),
    ],
  ));
}
