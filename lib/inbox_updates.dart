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

  static const vapidPublicKey = String.fromEnvironment('PASSY_VAPID_PUBLIC_KEY',
      defaultValue: 'BONknq6TEe_5p3nNwQvlEnp6THk4V21XxrGkPQmij7l3pj1K1kcdNLCC59pqZ_JWsP_aRzUskO-pjUeCpuSnOhA');
  String? pushAccount;
  bool pushing = false;
  bool get pushConfigured => inboxNotificationsAvailable && vapidPublicKey.isNotEmpty;

  void start() {
    load();
    loadConsignmentUpdates();
    loadDonationUpdates();
    timer = Timer.periodic(const Duration(seconds: 6), (_) {
      load();
      loadConsignmentUpdates();
      loadDonationUpdates();
    });
    pendingTimer = Timer.periodic(const Duration(seconds: 1), (_) => openPendingThread());
    openPendingThread();
  }

  Timer? pendingTimer;
  String? wantedThread;
  int wantedTicks = 0;

  /// Opens the conversation a tapped notification pointed at. The request is kept
  /// until the sign-in is restored and the conversation list has loaded, because a
  /// notification can cold-start Passy before either is ready.
  void openPendingThread() {
    final id = takePendingInboxThread();
    if (id != null) {
      wantedThread = id;
      wantedTicks = 0;
    }
    final wanted = wantedThread;
    if (wanted == null || !home.mounted) return;
    if (++wantedTicks > 120) {
      wantedThread = null;
      return;
    }
    if (db.auth.currentUser == null) return;
    final known = home.threads.any((row) => row['id'] == wanted);
    if (!known) {
      if (wantedTicks % 4 == 1) unawaited(load());
      return;
    }
    wantedThread = null;
    unawaited(openThread(wanted));
  }

  Future<void> openThread(String id) async {
    if (db.auth.currentUser == null) return;
    Map<String, dynamic>? thread;
    for (var attempt = 0; attempt < 3 && thread == null; attempt++) {
      thread = home.threads.where((row) => row['id'] == id).firstOrNull;
      if (thread == null) await load();
    }
    if (thread == null || !home.mounted) return;
    final chosen = thread;
    markRead(id);
    await Navigator.push(home.context, MaterialPageRoute<void>(
      builder: (_) => Chat(thread: chosen,
        onRead: () => markRead(id),
        onMeetingRead: () => markMeetingRead(id)),
    ));
  }

  /// Registers this browser for Web Push so messages arrive after Passy is closed.
  Future<void> ensurePush() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || pushAccount == uid || pushing) return;
    if (inboxNotificationPermission() != 'granted') return;
    pushing = true;
    try {
      if (await registerInboxPush()) pushAccount = uid;
    } finally {
      pushing = false;
    }
  }

  void dispose() {
    timer?.cancel();
    pendingTimer?.cancel();
  }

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
        notice(home.context, message,
          action: SnackBarAction(label: 'Xem', onPressed: () => home.exploreChapter(1)),
        );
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
        notice(home.context, message,
          action: SnackBarAction(
            label: 'Xem',
            onPressed: () => Navigator.pushNamed(home.context, '/donation'),
          ),
        );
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
    unawaited(clearInboxNotifications(thread));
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
        setInboxBadge(0);
        pushAccount = null;
        inboxPushRegistered.value = null;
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
      setInboxBadge(unreadCount);
      unawaited(ensurePush());
      final meetingChanged = previousMeetings != null && nextMeetings.entries.any((entry) =>
          hasUnreadMeeting(entry.key) && previousMeetings[entry.key] != entry.value);
      final changedThreads = previous == null ? <String>[] : [
        for (final entry in next.entries)
          if (isUnreadMessage(entry.key) && previous[entry.key]?['id'] != entry.value['id']) entry.key,
      ];
      if (meetingChanged || changedThreads.isNotEmpty) {
        var title = 'Passy';
        String? thread;
        String message;
        if (changedThreads.length == 1 && !meetingChanged) {
          thread = changedThreads.first;
          final row = home.threads.where((t) => t['id'] == thread).firstOrNull;
          final sender = row == null ? 'Hàng xóm' : home.inboxCounterpart(row, uid);
          final item = (row?['listings'] as Map?)?['title'];
          title = item is String && item.isNotEmpty ? '$sender · $item' : sender;
          message = preview(row ?? {'id': thread}) ?? 'Đã gửi cho bạn một tin nhắn.';
        } else if (meetingChanged && changedThreads.isEmpty) {
          final changed = nextMeetings.keys.where((key) =>
              hasUnreadMeeting(key) && previousMeetings[key] != nextMeetings[key]);
          thread = changed.length == 1 ? changed.first : null;
          message = changed.length == 1
              ? (preview({'id': thread}) ?? 'Có cập nhật lịch hẹn.')
              : 'Có cập nhật lịch hẹn trong Trò chuyện.';
          title = 'Lịch hẹn';
        } else {
          message = 'Bạn có tin mới trong ${{...changedThreads, ...nextMeetings.keys.where(hasUnreadMeeting)}.length} cuộc trò chuyện.';
        }
        playInboxSound();
        if (ModalRoute.of(home.context)?.isCurrent ?? false) {
          final target = thread;
          notice(home.context, title == 'Passy' ? message : '$title: $message',
            action: SnackBarAction(
              label: 'Xem',
              onPressed: () => target == null ? home.go(2) : unawaited(openThread(target)),
            ),
          );
        }
        await showInboxNotification(message, title: title, thread: thread);
      }
    } catch (_) {
      // Keep the last known inbox during a network interruption.
    } finally {
      loading = false;
    }
  }
}

/// Subscribes this browser to Web Push and saves it for the signed-in account.
Future<bool> registerInboxPush() async {
  final ok = await _registerInboxPush();
  inboxPushRegistered.value = ok;
  return ok;
}

/// Whether this browser is registered for Web Push (null: not known yet).
final inboxPushRegistered = ValueNotifier<bool?>(null);

Future<bool> _registerInboxPush() async {
  final uid = db.auth.currentUser?.id;
  if (InboxUpdates.vapidPublicKey.isEmpty || !inboxNotificationsAvailable ||
      uid == null || inboxNotificationPermission() != 'granted') return false;
  try {
    final json = await subscribeInboxPush(InboxUpdates.vapidPublicKey);
    if (json == null || db.auth.currentUser?.id != uid) return false;
    final sub = jsonDecode(json) as Map<String, dynamic>;
    final keys = Map<String, dynamic>.from(sub['keys'] as Map? ?? {});
    if (sub['endpoint'] == null || keys['p256dh'] == null || keys['auth'] == null) return false;
    await db.rpc('register_push_subscription', params: {
      'sub_endpoint': sub['endpoint'],
      'sub_p256dh': keys['p256dh'],
      'sub_auth': keys['auth'],
    });
    return true;
  } catch (_) {
    // Push is optional: the table or function may not be released yet.
    return false;
  }
}

/// Stops this browser receiving pushes for the account being signed out.
Future<void> unregisterInboxPush() async {
  try {
    final endpoint = await unsubscribeInboxPush();
    if (endpoint != null) {
      await db.rpc('unregister_push_subscription', params: {'sub_endpoint': endpoint});
    }
  } catch (_) {
    // Signing out must never be blocked by push cleanup.
  }
}

/// Always-visible notification status for the Messages page, so nobody silently
/// misses messages: it says whether notifications work and how to fix them.
class InboxNotificationButton extends StatefulWidget {
  const InboxNotificationButton({super.key, this.hideWhenOn = false});

  /// In a conversation the strip only appears when notifications are not working.
  final bool hideWhenOn;

  @override
  State<InboxNotificationButton> createState() => _InboxNotificationButton();
}

class _InboxNotificationButton extends State<InboxNotificationButton> with WidgetsBindingObserver {
  Timer? timer;
  bool busy = false;
  bool wasOn = false;
  String? flagAccount;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() {});
    });
    unawaited(loadFlag());
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  String? get uid => db.auth.currentUser?.id;

  Future<void> loadFlag() async {
    final id = uid;
    if (id == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      flagAccount = id;
      wasOn = prefs.getBool('passy.notif.was_on.$id') ?? false;
    });
  }

  Future<void> rememberOn() async {
    final id = uid;
    if (id == null || (wasOn && flagAccount == id)) return;
    wasOn = true;
    flagAccount = id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('passy.notif.was_on.$id', true);
  }

  Future<void> enable() async {
    setState(() => busy = true);
    final result = await requestInboxNotifications();
    if (result == 'granted') await registerInboxPush();
    if (!mounted) return;
    setState(() => busy = false);
    if (result == 'denied') {
      notice(context, 'Thông báo đang bị chặn. Hãy mở lại trong cài đặt trang của trình duyệt.');
    }
  }

  Future<void> retry() async {
    setState(() => busy = true);
    final ok = await registerInboxPush();
    if (!mounted) return;
    setState(() => busy = false);
    if (!ok) notice(context, 'Chưa kích hoạt được. Hãy tải lại trang rồi thử lại.');
  }

  Widget banner({
    required IconData icon,
    required Color color,
    required Color background,
    required String title,
    String? help,
    String? action,
    VoidCallback? onAction,
  }) {
    final row = Container(
      margin: EdgeInsets.fromLTRB(widget.hideWhenOn ? 12 : 0, widget.hideWhenOn ? 6 : 0, widget.hideWhenOn ? 12 : 0, 8),
      padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
      constraints: const BoxConstraints(minHeight: 40),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 8),
        Expanded(child: PassyText(title, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13))),
        if (action != null) TextButton(
          style: TextButton.styleFrom(foregroundColor: color, visualDensity: VisualDensity.compact),
          onPressed: busy ? null : onAction,
          child: PassyText(action, style: const TextStyle(fontWeight: FontWeight.w800)),
        ) else if (help != null) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Icon(Icons.info_outline, color: color, size: 18),
        ),
      ]),
    );
    if (action != null) {
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: busy ? null : onAction,
        child: row,
      );
    }
    if (help == null) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => showDialog<void>(context: context, builder: (dialog) => AlertDialog(
        title: PassyText(title),
        content: PassyText(help),
        actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const PassyText('Đã hiểu'))],
      )),
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    final permission = inboxNotificationPermission();
    const green = Color(0xFF2E7D32), amber = Color(0xFFE65100), red = Color(0xFFC62828);
    if (permission == 'unsupported') {
      final iphone = defaultTargetPlatform == TargetPlatform.iOS;
      return banner(
        icon: Icons.notifications_off_outlined,
        color: amber, background: const Color(0xFFFFF3E0),
        title: iphone ? 'Chưa nhận được thông báo · cách bật trên iPhone' : 'Trình duyệt này chưa hỗ trợ thông báo',
        help: iphone
            ? 'Trên iPhone: bấm nút Chia sẻ của Safari, chọn "Thêm vào Màn hình chính", rồi mở Passy từ biểu tượng đó và bật thông báo.'
            : 'Hãy dùng Chrome, Edge hoặc Firefox bản mới để nhận thông báo. Bạn vẫn thấy tin nhắn khi mở Passy.',
      );
    }
    if (permission == 'denied') {
      return banner(
        icon: Icons.notifications_off_outlined,
        color: red, background: const Color(0xFFFFEBEE),
        title: wasOn ? 'Thông báo đã bị tắt · bạn có thể bỏ lỡ tin' : 'Thông báo đang bị chặn · bạn có thể bỏ lỡ tin',
        help: 'Bạn có thể bỏ lỡ tin nhắn. Bấm biểu tượng ổ khóa cạnh địa chỉ trang, mở mục Thông báo, chọn Cho phép rồi tải lại trang.',
      );
    }
    if (permission != 'granted') {
      return banner(
        icon: Icons.notifications_none_rounded,
        color: amber, background: const Color(0xFFFFF3E0),
        title: wasOn ? 'Thông báo đã bị tắt' : 'Bạn chưa bật thông báo',
        action: 'Bật thông báo',
        onAction: enable,
      );
    }
    return ValueListenableBuilder<bool?>(
      valueListenable: inboxPushRegistered,
      builder: (_, registered, _) {
        if (registered == true) {
          unawaited(rememberOn());
          if (widget.hideWhenOn) return const SizedBox.shrink();
          return banner(
            icon: Icons.notifications_active_outlined,
            color: green, background: const Color(0xFFE8F5E9),
            title: 'Thông báo đang bật',
          );
        }
        return banner(
          icon: Icons.sync_problem_outlined,
          color: amber, background: const Color(0xFFFFF3E0),
          title: registered == null ? 'Đang kích hoạt thông báo…' : 'Chưa nhận được thông báo khi đóng trang',
          action: 'Thử lại',
          onAction: retry,
        );
      },
    );
  }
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
    content: Text(reason),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Để sau')),
      FilledButton(onPressed: () async {
        final result = await requestInboxNotifications();
        if (result == 'granted') await registerInboxPush();
        if (!dialog.mounted) return;
        Navigator.pop(dialog);
        if (context.mounted && result == 'granted') notice(context, 'Đã bật thông báo Passy.');
      }, child: const Text('Bật thông báo')),
    ],
  ));
}
