part of 'cloud_app.dart';

class InboxUpdates {
  InboxUpdates(this.home);
  final _Home home;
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
  /// What the server already knows this account has read, per conversation, so
  /// the same mark is not sent twice. Read state lives on the server (table
  /// conversation_reads) so every device and every new sign-in agrees; the copy
  /// in SharedPreferences only bridges the moment before the server answers.
  final serverRead = <String, String>{};
  final serverMeetings = <String, String>{};
  /// Off when the server has no conversation_reads table yet (older database).
  bool serverReads = true;
  static const readFields = 'conversation_reads(last_read_at,last_read_message_id,meeting_event)';

  Future<void> saveRead(String thread, {String? message, String? meeting}) async {
    if (!serverReads) return;
    try {
      await db.rpc('mark_conversation_read', params: {
        'target': thread,
        'message': message,
        'meeting': meeting,
      });
    } catch (error, stack) {
      if (message != null && serverRead[thread] == message) serverRead.remove(thread);
      if (meeting != null && serverMeetings[thread] == meeting) serverMeetings.remove(thread);
      if (error is PostgrestException && error.code == 'PGRST202') {
        serverReads = false;
        return;
      }
      reportPassyError(error, stack, 'inbox_updates:saveRead');
    }
  }

  /// Whether the server's read mark covers [message].
  static bool readCovers(Map? mark, Map message) {
    if (mark == null) return false;
    if (mark['last_read_message_id'] == message['id']) return true;
    final readAt = DateTime.tryParse('${mark['last_read_at']}');
    final sentAt = DateTime.tryParse('${message['created_at']}');
    return readAt != null && sentAt != null && !sentAt.isAfter(readAt);
  }

  /// The signed-in account's own read mark embedded in a conversation row.
  static Map? readMark(Map row) =>
      (row['conversation_reads'] as List?)?.whereType<Map>().firstOrNull;

  bool hasUnreadMeeting(dynamic id) => account == db.auth.currentUser?.id &&
      meetingEvents[id] != null && readMeetings[id] != meetingEvents[id];

  void markMeetingRead(String thread) {
    final event = meetingEvents[thread];
    if (event == null || account != db.auth.currentUser?.id) return;
    readMeetings[thread] = event;
    prefs?.setString('passy.meetings.$account.$thread', event);
    if (serverMeetings[thread] != event) {
      serverMeetings[thread] = event;
      unawaited(saveRead(thread, meeting: event));
    }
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

  /// Conversations, appointments and consignment changes arrive through
  /// Supabase Realtime; a slow poll covers missed events, and nothing runs
  /// while Passy is in the background.
  late final live = LiveRefresh(
    name: 'inbox',
    refresh: () async {
      await load();
      await loadConsignmentUpdates();
      await loadDonationUpdates();
      openPendingThread();
    },
    tables: const [
      LiveTable('messages', event: PostgresChangeEvent.insert),
      LiveTable('conversations', event: PostgresChangeEvent.insert),
      LiveTable('appointments'),
      LiveTable('consignment_requests'),
      // Reading a conversation on another device clears the dot here too.
      LiveTable('conversation_reads'),
    ],
  );

  void start() {
    live.start();
    // Local check only (no network): a tapped notification hands over its
    // conversation asynchronously.
    pendingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (passyVisible) openPendingThread();
    });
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
    if (wanted.startsWith('admin:')) {
      wantedThread = null;
      unawaited(Navigator.push(home.context, MaterialPageRoute<void>(
        builder: (_) => DeferredPage(load: admin.loadLibrary, build: () => admin.AdminShell(initial: wanted.substring(6))),
      )));
      return;
    }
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
    live.dispose();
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
    } catch (error, stack) {
      reportPassyError(error, stack, 'inbox_updates:154');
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
    } catch (error, stack) {
      reportPassyError(error, stack, 'inbox_updates:199');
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

  /// Marks a conversation read up to [message] (default: its latest message).
  void markRead(String thread, {String? message}) {
    final id = message ?? latest[thread]?['id'] as String?;
    if (id == null || db.auth.currentUser == null) return;
    if (serverRead[thread] != id) {
      serverRead[thread] = id;
      unawaited(saveRead(thread, message: id));
    }
    if (account != db.auth.currentUser?.id || read[thread] == id) return;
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
        home.setState(() { account = null; _lastInboxRows = null; latest = {}; meetingEvents = {}; read.clear(); readMeetings.clear(); serverRead.clear(); serverMeetings.clear(); });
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
      Future<List<Map<String, dynamic>>> fetch(bool withReads) => db.from('conversations')
          .select('${_Home.inboxFields},messages(id,sender_id,body,created_at),appointments(id,proposer_id,status,meet_at,buyer_done,seller_done,created_at)'
              '${withReads ? ',$readFields' : ''}')
          .order('created_at', ascending: false, referencedTable: 'messages')
          .limit(1, referencedTable: 'messages')
          .order('created_at', ascending: false, referencedTable: 'appointments')
          .limit(1, referencedTable: 'appointments');
      List<Map<String, dynamic>> rows;
      try {
        rows = await fetch(serverReads);
      } on PostgrestException catch (error) {
        if (!serverReads || error.code != 'PGRST200') rethrow;
        serverReads = false;
        rows = await fetch(false);
      }
      if (!home.mounted || db.auth.currentUser?.id != uid) return;
      final previous = account == uid ? latest : null;
      final previousMeetings = account == uid ? meetingEvents : null;
      final nextMeetings = <String, String>{};
      if (account != uid) { read.clear(); readMeetings.clear(); serverRead.clear(); serverMeetings.clear(); }
      final backfill = <(String, String?, String?)>[];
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
        final mark = readMark(row);
        final savedMeeting = prefs?.getString('passy.meetings.$uid.$id');
        final serverMeeting = mark?['meeting_event'] as String?;
        if (serverMeeting != null) {
          serverMeetings[id] = serverMeeting;
          if (readMeetings[id] == null || serverMeeting == nextMeetings[id]) readMeetings[id] = serverMeeting;
        }
        if (savedMeeting != null) {
          // A mark made on this device before the server knew wins only for the
          // event it was made for; it is then copied to the server.
          if (savedMeeting == nextMeetings[id] && serverMeeting != savedMeeting) {
            readMeetings[id] = savedMeeting;
            if (serverReads) {
              serverMeetings[id] = savedMeeting;
              backfill.add((id, null, savedMeeting));
            }
          } else {
            readMeetings.putIfAbsent(id, () => savedMeeting);
          }
        }
        final messages = row['messages'] as List;
        if (messages.isNotEmpty) next[id] = Map<String, dynamic>.from(messages.first as Map);
        final message = next[id];
        final saved = prefs?.getString('passy.inbox.$uid.$id');
        if (message != null && readCovers(mark, message)) {
          read[id] = message['id'] as String;
          serverRead[id] = message['id'] as String;
          if (saved != message['id']) prefs?.setString('passy.inbox.$uid.$id', message['id'] as String);
        } else if (saved != null) {
          read[id] = saved;
          if (serverReads && message != null && saved == message['id'] && serverRead[id] != saved) {
            serverRead[id] = saved;
            backfill.add((id, saved, null));
          }
        }
      }
      for (final (thread, message, meeting) in backfill) {
        unawaited(saveRead(thread, message: message, meeting: meeting));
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
      setInboxBadge(unreadCount + home.staff.total);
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
    } catch (error, stack) {
      reportPassyError(error, stack, 'inbox_updates:353');
      // Keep the last known inbox during a network interruption.
    } finally {
      loading = false;
    }
  }
}

/// Saves "read up to [message]" for a conversation opened outside the inbox list
/// (from a listing page or the seller's askers list): on this device and on the
/// server, so the inbox and every other device agree on the next load.
Future<void> rememberConversationRead(String thread, String message) async {
  final uid = db.auth.currentUser?.id;
  if (uid == null) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (uid != db.auth.currentUser?.id) return;
    await prefs.setString('passy.inbox.$uid.$thread', message);
    await db.rpc('mark_conversation_read', params: {'target': thread, 'message': message});
  } catch (error, stack) {
    reportPassyError(error, stack, 'inbox_updates:rememberRead');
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
  } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_updates:405');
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
  } catch (error, stack) {
    reportPassyError(error, stack, 'inbox_updates:400');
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
    // Notice permission changes made outside Passy (local check, no network).
    timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted && passyVisible) setState(() {});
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
      notice(context, kIsWeb ? 'Thông báo đang bị chặn. Hãy mở lại trong cài đặt trang của trình duyệt.' : 'Thông báo đang bị chặn. Mở Cài đặt > Ứng dụng > Passy > Thông báo để bật lại.');
    }
  }

  Future<void> retry() async {
    setState(() => busy = true);
    final ok = await registerInboxPush();
    if (!mounted) return;
    setState(() => busy = false);
    if (!ok) notice(context, kIsWeb ? 'Chưa kích hoạt được. Hãy tải lại trang rồi thử lại.' : 'Chưa kích hoạt được. Hãy mở lại Passy rồi thử lại.');
  }

  Future<void> askPermission() async {
    setState(() => busy = true);
    final result = await requestInboxNotifications();
    if (result == 'granted') await registerInboxPush();
    if (!mounted) return;
    setState(() => busy = false);
    if (result == 'denied') {
      notice(context, kIsWeb ? 'Thông báo đang bị chặn. Bấm ổ khóa cạnh địa chỉ trang, chọn Thông báo > Cho phép rồi tải lại trang.' : 'Thông báo đang bị chặn. Mở Cài đặt > Ứng dụng > Passy > Thông báo để bật lại.');
    } else if (result != 'granted') {
      notice(context, 'Trình duyệt này chưa hỗ trợ thông báo.');
    }
  }

  Widget banner({
    required IconData icon,
    required Color color,
    required String title,
    required VoidCallback? onTap,
  }) {
    if (widget.hideWhenOn) {
      return Tooltip(
        message: title,
        child: IconButton(
          visualDensity: VisualDensity.compact,
          icon: Icon(icon, color: color, size: 22),
          onPressed: busy ? null : onTap,
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: color),
        icon: Icon(icon, size: 20),
        label: PassyText(title),
        onPressed: busy ? null : onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final permission = inboxNotificationPermission();
    const green = Color(0xFF2E7D32), amber = Color(0xFFE65100), red = Color(0xFFC62828);
    if (permission == 'unsupported') {
      // The app build without a Firebase project has no notifications to offer.
      if (!kIsWeb) return const SizedBox.shrink();
      return banner(
        icon: Icons.notifications_off_outlined, color: amber,
        title: 'Trình duyệt chưa hỗ trợ thông báo',
        onTap: () => notice(context, defaultTargetPlatform == TargetPlatform.iOS
            ? 'Trên iPhone: Chia sẻ > Thêm vào Màn hình chính, rồi mở Passy từ biểu tượng đó.'
            : 'Hãy dùng Chrome, Edge hoặc Firefox bản mới để nhận thông báo.'),
      );
    }
    if (permission == 'denied') {
      return banner(
        icon: Icons.notifications_off_outlined, color: red,
        title: wasOn ? 'Thông báo đã bị tắt' : 'Thông báo đang bị chặn',
        onTap: askPermission,
      );
    }
    if (permission != 'granted') {
      return banner(
        icon: Icons.notifications_none_rounded, color: amber,
        title: wasOn ? 'Thông báo đã bị tắt · bấm để bật' : 'Bật thông báo Passy',
        onTap: askPermission,
      );
    }
    return ValueListenableBuilder<bool?>(
      valueListenable: inboxPushRegistered,
      builder: (_, registered, _) {
        if (registered == true) {
          unawaited(rememberOn());
          if (widget.hideWhenOn) return const SizedBox.shrink();
          return banner(
            icon: Icons.notifications_active_outlined, color: green,
            title: 'Thông báo đang bật',
            onTap: null,
          );
        }
        return banner(
          icon: Icons.sync_problem_outlined, color: amber,
          title: registered == null ? 'Đang kích hoạt thông báo…' : 'Chưa nhận thông báo khi đóng trang · bấm để thử lại',
          onTap: registered == null ? null : retry,
        );
      },
    );
  }
}

extension FirstVisitLocation on _Home {
  Future<void> requestFirstVisitLocation() async {
    try {
      if (!mounted) return;
      final fix = await currentDevicePosition();
      if (!mounted) return;
      setState(() {
        firstVisitPosition = LatLng(fix.latitude, fix.longitude);
        nearbyPreviewRows = null;
      });
      unawaited(refreshNearbyPreview());
      final label = await suggestedMarketArea(fix.latitude, fix.longitude);
      if (mounted && label != null) setState(() => firstVisitArea = label);
    } catch (error, stack) {
      reportPassyError(error, stack, 'inbox_updates:592');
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
      final rows = await listingRepository.nearby(point.latitude, point.longitude);
      await _loadStagePins(rows);
      if (mounted && version == nearbyPreviewVersion) {
        setState(() => nearbyPreviewRows = rows);
      }
    } catch (failure, trace) { reportPassyError(failure, trace, 'inbox_updates:631');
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
