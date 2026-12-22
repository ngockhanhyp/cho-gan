part of 'cloud_app.dart';

DateTime? meetingTimeFromMessage(String message, DateTime now) {
  final text = message.toLowerCase();
  final time = RegExp(r'(?:^|[^\d])([01]?\d|2[0-3])(?:[:h]([0-5]\d)|\s*(?:giờ|h)(?![\p{L}\d])(?:\s+([0-5]?\d)(?!\d|/))?)', unicode: true)
      .firstMatch(text);
  if (time == null) return null;
  var hour = int.parse(time[1]!);
  if (hour < 12 && RegExp(r'chiều|tối').hasMatch(text)) hour += 12;
  final minute = int.tryParse(time[2] ?? time[3] ?? '') ?? 0;
  var day = DateTime(now.year, now.month, now.day);
  final date = RegExp(r'\b(\d{1,2})/(\d{1,2})(?:/(\d{4}))?\b').firstMatch(text);
  final relative = RegExp(r'hôm nay|ngày mai|\bmai\b|ngày kia').firstMatch(text)?.group(0);
  if (date != null) {
    final d = int.parse(date[1]!);
    final m = int.parse(date[2]!);
    final y = int.tryParse(date[3] ?? '') ?? now.year;
    day = DateTime(y, m, d);
    if (day.month != m || day.day != d) return null;
  } else if (relative != null && relative != 'hôm nay') {
    day = DateTime(now.year, now.month, now.day + (relative == 'ngày kia' ? 2 : 1));
  }
  final result = DateTime(day.year, day.month, day.day, hour, minute);
  return result.isAfter(now) && result.isBefore(now.add(const Duration(days: 90)))
      ? result : null;
}

Future<({String place, DateTime time})?> pickMeeting(
  BuildContext context, Map<String, dynamic> thread,
  {DateTime? suggested, bool preview = false}
) async {
    if (!preview && db.auth.currentUser?.id != thread['seller_id']) return null;
    final now = DateTime.now();
    var meetingTime = suggested ?? now.add(const Duration(hours: 1));
    final listingDescription = thread['listings']?['description'] as String? ?? '';
    final defaultPlace = preview ? null : defaultAccountPlace(db.auth.currentUser);
    final location = TextEditingController(
      text: defaultPlace == null ? _suggestedPickup(listingDescription)
          : displayMarketArea(defaultPlace.location.area),
    );
    LatLng? meetingPin;
    LatLng? listingPoint;
    if (!preview && thread['listing_id'] != null) {
      try {
        final place = await db.rpc('stage_my_place', params: {'target': thread['listing_id']}).maybeSingle();
        if (place != null) listingPoint = LatLng((place['lat'] as num).toDouble(), (place['lng'] as num).toDouble());
      } catch (error, stack) {
        reportPassyError(error, stack, 'trust:47');
        // Manual meeting selection is still available.
      }
      if (!context.mounted) { location.dispose(); return null; }
    }
    final place = await showDialog<String>(context: context, builder: (c) =>
      StatefulBuilder(builder: (dialog, redraw) {
        final pin = meetingPin;
        final coords = pin == null ? '' : '${pin.latitude.toStringAsFixed(6)},${pin.longitude.toStringAsFixed(6)}';
        return AlertDialog(title: const PassyText('Hẹn gặp'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(MaterialLocalizations.of(dialog).formatFullDate(meetingTime)),
              onPressed: () async {
                final day = await showDatePicker(context: dialog,
                  initialDate: meetingTime, firstDate: now,
                  lastDate: now.add(const Duration(days: 90)));
                if (day == null || !dialog.mounted) return;
                redraw(() => meetingTime = DateTime(day.year, day.month, day.day,
                    meetingTime.hour, meetingTime.minute));
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(TimeOfDay.fromDateTime(meetingTime).format(dialog)),
              onPressed: () async {
                final time = await showTimePicker(context: dialog,
                    initialTime: TimeOfDay.fromDateTime(meetingTime));
                if (time == null || !dialog.mounted) return;
                redraw(() => meetingTime = DateTime(meetingTime.year,
                    meetingTime.month, meetingTime.day, time.hour, time.minute));
              },
            ),
            TextField(controller: location, maxLength: 200, decoration: const InputDecoration(hintText: 'Tên điểm hẹn')),
            if (listingPoint != null)
              TextButton.icon(icon: const Icon(Icons.pin_drop_outlined),
                label: const Text('Chia sẻ vị trí gốc của tin trong lời hẹn'),
                onPressed: () => redraw(() {
                  meetingPin = listingPoint;
                  location.clear();
                })),
            TextButton.icon(icon: const Icon(Icons.place), label: Text(pin == null ? 'Gửi ghim trong cuộc hẹn' : 'Sửa ghim điểm hẹn'),
              onPressed: () async {
                final next = await chooseMarketPoint(dialog, initial: pin, title: 'Chọn điểm hẹn chính xác');
                if (dialog.mounted && next != null) redraw(() => meetingPin = next);
              }),
            if (!preview)
              TextButton.icon(
                icon: const Icon(Icons.place_outlined),
                label: const PassyText('Chọn địa chỉ đã lưu hoặc trên bản đồ'),
                onPressed: () async {
                  final choice = await pickListingPlace(dialog,
                    currentArea: defaultPlace?.location.area ?? '', initial: pin);
                  if (!dialog.mounted || choice == null) return;
                  redraw(() {
                    meetingPin = choice.location.point;
                    location.text = displayMarketArea(choice.location.area);
                  });
                },
              ),
            if (pin != null) TextButton(onPressed: () => redraw(() => meetingPin = null), child: Text('Bỏ ghim · $coords')),
          ])), actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(onPressed: () {
              if (!meetingTime.isAfter(DateTime.now()) ||
                  meetingTime.isAfter(DateTime.now().add(const Duration(days: 90)))) {
                notice(c, 'Chọn giờ hẹn trong 90 ngày tới.');
                return;
              }
              final text = [location.text.trim(), if(pin != null) '📍 $coords'].where((s)=>s.isNotEmpty).join('\n');
              if(text.length < 3 || text.length > 200){notice(c,'Điểm hẹn cần từ 3 đến 200 ký tự, bao gồm ghim.');return;}
              Navigator.pop(c,text);
            }, child: const Text('Gửi lời hẹn')),
          ]);
      }));
    location.dispose();
    if (place == null || !context.mounted) return null;
  return (place: place, time: meetingTime);
}

class MeetingPage extends StatefulWidget {
  final Map<String, dynamic> thread;
  final VoidCallback? onRead;
  final DateTime? suggestedTime;
  final bool preview;
  const MeetingPage({super.key, required this.thread, this.onRead,
    this.suggestedTime, this.preview = false});
  @override
  State<MeetingPage> createState() => _MeetingPage();
}

class _MeetingPage extends State<MeetingPage> {
  List<Map<String, dynamic>> meetings = [];
  Set<String> reviewed = {};
  bool loading = true, busy = false;
  String? error;
  LiveRefresh? live;
  int loadVersion = 0;
  @override
  void initState() {
    super.initState();
    if (widget.preview) {
      loading = false;
    } else {
      load();
    }
    if (widget.suggestedTime case final at?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) propose(suggested: at);
      });
    }
    if (widget.preview) return;
    live = LiveRefresh(
      name: 'meetings',
      refresh: () async { if (!busy) await load(); },
      tables: [LiveTable('appointments', column: 'conversation_id', value: widget.thread['id'])],
      fallback: const Duration(seconds: 30),
      offline: const Duration(seconds: 6),
    )..start();
  }

  @override
  void dispose() {
    live?.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final version = ++loadVersion;
    try {
      final rows = await db
          .from('appointments')
          .select()
          .eq('conversation_id', widget.thread['id'])
          .order('created_at', ascending: false);
      final reviews = await db
          .from('reviews')
          .select('appointment_id')
          .eq('reviewer_id', db.auth.currentUser!.id);
      if (mounted && version == loadVersion) {
        setState(() {
          meetings = rows;
          reviewed = reviews.map((r) => r['appointment_id'] as String).toSet();
          loading = false;
          error = null;
        });
        if (ModalRoute.of(context)?.isCurrent ?? false) widget.onRead?.call();
      }
    } catch (e) {
      if (mounted && version == loadVersion) {
        setState(() {
          error = friendly(e);
          loading = false;
        });
      }
    }
  }

  Future<void> act(String id, String action) async {
    setState(() => busy = true);
    try {
      await db.rpc(
        'respond_meeting',
        params: {'meeting': id, 'action': action},
      );
      await load();
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> propose({DateTime? suggested}) async {
    final choice = await pickMeeting(context, widget.thread,
        suggested: suggested, preview: widget.preview);
    if (choice == null || !mounted) return;
    if (widget.preview) {
      notice(context, 'Đã tạo lịch hẹn mẫu.');
      return;
    }
    setState(() => busy = true);
    try {
      await db.rpc(
        'propose_meeting',
        params: {
          'thread': widget.thread['id'],
          'location': choice.place,
          'meeting_time': choice.time.toUtc().toIso8601String(),
        },
      );
      await load();
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review(String id) async {
    int stars = 5;
    final comment = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const PassyText('Trải nghiệm giao dịch'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                children: List.generate(
                  5,
                  (i) => IconButton(
                    onPressed: () => set(() => stars = i + 1),
                    icon: Icon(
                      i < stars ? Icons.star : Icons.star_border,
                      color: brand,
                    ),
                  ),
                ),
              ),
              TextField(
                controller: comment,
                maxLength: 1000,
                maxLines: 3,
                decoration:  InputDecoration(
                  hintText: tr('Chia sẻ lịch sự và đúng trải nghiệm'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const PassyText('Để sau'),
            ),
            FilledButton(
              onPressed: () {
                if (comment.text.trim().length >= 3) Navigator.pop(c, true);
              },
              child: const PassyText('Gửi đánh giá'),
            ),
          ],
        ),
      ),
    );
    final body = comment.text.trim();
    comment.dispose();
    if (result != true) return;
    setState(() => busy = true);
    try {
      await db.rpc(
        'leave_review',
        params: {'meeting': id, 'stars': stars, 'comment': body},
      );
      await load();
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final uid = db.auth.currentUser?.id;
    final sellerId = widget.thread['seller_id'];
    final isSeller = widget.preview || (uid != null && uid == sellerId);
    final active = meetings.any(
      (m) => m['status'] == 'accepted' || (m['status'] == 'proposed' && m['proposer_id'] == sellerId && DateTime.parse(m['meet_at']).isAfter(DateTime.now())),
    );
    return Scaffold(
      appBar: AppBar(title: const PassyText('Lịch hẹn giao dịch')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Text(
                      widget.thread['listings']?['title'] ?? tr('Món đồ'),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const PassyText(
                      'Người bán chọn điểm hẹn. Người mua đến điểm đã xác nhận. Hãy chọn nơi công cộng và chỉ xác nhận hoàn tất sau khi giao nhận xong.',
                    ),
                    if (error != null)
                      PassyText(error!, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 20),
                    if (!active && !isSeller)
                      const PassyText('Đang chờ người bán gửi địa điểm và giờ hẹn.'),
                    if (!active && isSeller)
                      FilledButton.icon(
                        onPressed: busy ? null : propose,
                        icon: const Icon(Icons.event_available),
                        label: const PassyText('Chọn điểm và giờ hẹn'),
                      ),
                    if (inboxNotificationsAvailable && isSeller && meetings.any((meeting) =>
                        meeting['status'] == 'proposed' && meeting['proposer_id'] == sellerId &&
                        DateTime.parse(meeting['meet_at']).isAfter(DateTime.now())))
                      const InboxNotificationButton(),
                    ...meetings.map((m) {
                      final at = DateTime.parse(m['meet_at']).toLocal();
                      final expired = m['status'] == 'proposed' && !at.isAfter(DateTime.now());
                      final needsSeller = m['status'] == 'proposed' && m['proposer_id'] != sellerId;
                      final status = expired ? 'expired' : needsSeller ? 'needs_seller' : m['status'];
                      final done = uid == widget.thread['buyer_id']
                          ? m['buyer_done']
                          : m['seller_done'];
                      return Card(
                        margin: const EdgeInsets.only(top: 16),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.schedule, color: brand),
                                title: const PassyText('Thời gian'),
                                subtitle: Text(
                                  '${at.day}/${at.month}/${at.year} · ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
                                ),
                              ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.place_outlined, color: brand),
                                title: const PassyText('Địa điểm gặp'),
                                subtitle: Text(m['place']),
                              ),
                              const SizedBox(height: 8),
                              PassyText(
                                {
                                      'proposed': 'Đang chờ xác nhận',
                                      'accepted': 'Hai bên đã đồng ý',
                                      'cancelled': 'Đã hủy',
                                      'expired': 'Đề xuất đã hết hạn',
                                      'needs_seller': 'Đang chờ người bán chọn lại điểm hẹn',
                                      'completed': 'Hai bên đã hoàn tất',
                                    }[status] ??
                                    status,
                                style: const TextStyle(color: brand),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (status == 'accepted')
                                    OutlinedButton.icon(
                                      onPressed: () => launchUrl(
                                        googleMapsUrl((m['place'] as String).split('📍 ').last.trim(), directions: true),
                                        mode: LaunchMode.externalApplication,
                                      ),
                                      icon: const Icon(Icons.directions_outlined),
                                      label: const Text('Mở chỉ đường'),
                                    ),
                                  if (status == 'proposed' && !isSeller)
                                    FilledButton(
                                      onPressed: busy
                                          ? null
                                          : () => act(m['id'], 'accept'),
                                      child: const PassyText('Đồng ý lịch hẹn'),
                                    ),
                                  if (status == 'accepted')
                                    FilledButton(
                                      onPressed: busy || done
                                          ? null
                                          : () => act(m['id'], 'complete'),
                                      child: PassyText(
                                        done
                                            ? 'Đã xác nhận · chờ bên kia'
                                            : 'Tôi đã giao dịch xong',
                                      ),
                                    ),
                                  if (['proposed', 'accepted'].contains(status))
                                    TextButton(
                                      onPressed: busy
                                          ? null
                                          : () => act(m['id'], 'cancel'),
                                      child: const PassyText('Hủy hẹn'),
                                    ),
                                  if (status == 'completed' &&
                                      !reviewed.contains(m['id']))
                                    FilledButton(
                                      onPressed: busy
                                          ? null
                                          : () => review(m['id']),
                                      child: const PassyText('Đánh giá'),
                                    ),
                                  if (reviewed.contains(m['id']))
                                    const PassyText(
                                      'Bạn đã đánh giá giao dịch này.',
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
        ),
      ),
    );
  }
}

class MemberPage extends StatefulWidget {
  final String id, name;
  const MemberPage({super.key, required this.id, required this.name});
  @override
  State<MemberPage> createState() => _MemberPage();
}

class _MemberPage extends State<MemberPage> {
  List<Map<String, dynamic>> reviews = [], publicListings = [];
  Map<String, dynamic>? publicProfile;
  bool blocked = false, loading = true;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final profile = db.from('profiles').select('name,area')
          .eq('id', widget.id).maybeSingle();
      final items = db.from('listings').select('*,profiles!owner_id(name)')
          .eq('owner_id', widget.id).eq('moderated', false)
          .inFilter('status', ['available', 'reserved'])
          .order('created_at', ascending: false);
      final data = await Future.wait<dynamic>([profile, items]);
      final r = await db
          .from('reviews')
          .select('*,profiles!reviewer_id(name)')
          .eq('reviewee_id', widget.id)
          .order('created_at', ascending: false);
      bool b = false;
      if (db.auth.currentUser != null) {
        b =
            await db
                .from('blocks')
                .select()
                .eq('blocker_id', db.auth.currentUser!.id)
                .eq('blocked_id', widget.id)
                .maybeSingle() !=
            null;
      }
      if (mounted) {
        setState(() {
          publicProfile = data[0] as Map<String, dynamic>?;
          publicListings = List<Map<String, dynamic>>.from(data[1] as List);
          reviews = r;
          error = null;
          blocked = b;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = friendly(e);
          loading = false;
        });
      }
    }
  }

  Future<void> toggle() async {
    if (db.auth.currentUser == null) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const Login()),
      );
      if (db.auth.currentUser == null) return;
    }
    try {
      if (blocked) {
        await db
            .from('blocks')
            .delete()
            .eq('blocker_id', db.auth.currentUser!.id)
            .eq('blocked_id', widget.id);
      } else {
        await db.from('blocks').insert({
          'blocker_id': db.auth.currentUser!.id,
          'blocked_id': widget.id,
        });
      }
      await load();
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const PassyText('Hồ sơ công khai')),
    body: PageBody(
      maxWidth: 820,
      children: [
        const CircleAvatar(
          radius: 40,
          child: Icon(Icons.person_outline, size: 40),
        ),
        const SizedBox(height: 20),
        Text(
          capitalizeOpening(publicProfile?['name'] as String? ?? widget.name),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        if ((publicProfile?['area'] as String?)?.trim().isNotEmpty == true)
          Text(displayMarketArea(publicProfile!['area'] as String), textAlign: TextAlign.center),
        const SizedBox(height: 16),
        const SectionTitle('Độ uy tín'),
        Text(
          reviews.isEmpty
              ? tr('Chưa có đánh giá')
              : '${(reviews.fold<int>(0, (s, r) => s + (r['rating'] as int)) / reviews.length).toStringAsFixed(1)} / 5 · ${reviews.length} đánh giá',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        const PassyText(
          'Đánh giá đến từ giao dịch hai bên đã xác nhận. Đây là phản hồi cộng đồng, không phải bảo đảm chất lượng hàng.',
        ),
        if (db.auth.currentUser?.id != widget.id)
          TextButton.icon(
            onPressed: toggle,
            icon: Icon(blocked ? Icons.lock_open : Icons.block),
            label: PassyText(blocked ? 'Bỏ chặn người này' : 'Chặn liên hệ mới'),
          ),
        if (loading) const Center(child: CircularProgressIndicator()),
        if (error != null) PassyText(error!),
        if (!loading && error == null) ...[
          const SectionTitle('Món đang trưng bày'),
          if (publicListings.isEmpty)
            const ListTile(title: PassyText('Chưa có món đang trưng bày')),
          for (final item in publicListings)
            ListTile(
              leading: ListingImage(path: item['image_path'] ?? '', size: 48),
              title: MarketplaceListingTitle(item),
              subtitle: Text(money(item['price'])),
              trailing: StatusBadge(item['status'] as String?),
              onTap: () => Navigator.push(c, _listingDetailRoute(item, source: 'profile')),
            ),
          const SizedBox(height: 16),
          const SectionTitle('Đánh giá giao dịch'),
        ],
        ...reviews.map(
          (r) => ListTile(
            title: Text(
              '${r['rating']} ★ · ${r['profiles']?['name'] ?? 'Thành viên'}',
            ),
            subtitle: Text(r['body']),
          ),
        ),
      ],
    ),
  );
}

class ModerationPage extends StatefulWidget {
  const ModerationPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<ModerationPage> createState() => _ModerationPage();
}

class _ModerationPage extends State<ModerationPage> {
  bool reopenQueueAvailable = false;
  List<Map<String, dynamic>> reports = [];
  String? error;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      if (await db.rpc('has_passy_staff_permission', params: {'permission': 'reports'}) != true) {
        throw const AuthException('Tài khoản chưa được cấp quyền quản trị.');
      }
      try {
        await db.from('chat_reopen_requests').select('conversation_id').limit(0);
        if (mounted) setState(() => reopenQueueAvailable = true);
      } catch (error, stack) {
        reportPassyError(error, stack, 'trust:640');
        // The shared backend may be on the previous schema during staging.
      }
      final r = await db
          .from('reports')
          .select('*,listings(title)')
          .eq('resolved', false)
          .order('created_at');
      final messageIds = r.map((row) => row['message_id']).whereType<String>().toSet();
      final reported = messageIds.isEmpty ? <Map<String, dynamic>>[] : await db.from('messages')
          .select('id,body,image_path').inFilter('id', messageIds.toList());
      final messagesById = {for (final message in reported) message['id']: message};
      if (mounted) {
        setState(() {
          reports = [
            for (final row in r) {...row, 'reported_message': messagesById[row['message_id']]},
          ];
          loading = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = friendly(e);
          loading = false;
        });
      }
    }
  }

  Future<void> resolve(String id, bool hide) async {
    try {
      await db.rpc(
        'resolve_report',
        params: {'report': id, 'hide_listing': hide},
      );
      await load();
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  Future<void> openReopenQueue() async {
    try {
      final rows = await db.from('chat_reopen_requests')
          .select('conversation_id,reason,requested_at')
          .isFilter('decided_at', null).order('requested_at');
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (dialog) => SimpleDialog(
        title: const PassyText('Yêu cầu mở lại trò chuyện'),
        children: [
          if (rows.isEmpty) const ListTile(title: PassyText('Chưa có yêu cầu')),
          for (final row in rows)
            ListTile(
              title: Text(row['reason'] as String),
              subtitle: Text(row['conversation_id'] as String),
              onTap: () async {
                final decision = await showDialog<bool>(
                  context: dialog, builder: (confirm) => AlertDialog(
                    title: const PassyText('Xử lý yêu cầu'),
                    content: Text(row['reason'] as String),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(confirm, false),
                          child: const PassyText('Từ chối')),
                      FilledButton(onPressed: () => Navigator.pop(confirm, true),
                          child: const PassyText('Mở lại trò chuyện')),
                    ],
                  ));
                if (decision == null || !dialog.mounted) return;
                try {
                  await db.rpc('decide_chat_reopen',
                      params: {'target': row['conversation_id'], 'approve': decision});
                  if (dialog.mounted) Navigator.pop(dialog);
                  if (mounted) await openReopenQueue();
                } catch (error) {
                  if (mounted) notice(context, friendly(error));
                }
              },
            ),
        ],
      ));
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: widget.embedded ? null : AppBar(title: const PassyText('Quản trị báo cáo'), actions: [
      if (reopenQueueAvailable)
        IconButton(
          tooltip: tr('Yêu cầu mở lại trò chuyện'),
          icon: const Icon(Icons.lock_open),
          onPressed: openReopenQueue,
        ),
    ]),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(24),
            children: [
              if (widget.embedded && reopenQueueAvailable)
                Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                  onPressed: openReopenQueue,
                  icon: const Icon(Icons.lock_open),
                  label: const PassyText('Yêu cầu mở lại trò chuyện'),
                )),
              if (error != null) PassyText(error!),
              if (reports.isEmpty && error == null)
                const PassyText('Không có báo cáo chờ xử lý.'),
              ...reports.map(
                (r) => Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r['listings']?['title'] ?? tr('Tin đã ẩn'),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (r['message_id'] != null) ...[
                          const SizedBox(height: 6),
                          const PassyText('Báo cáo tin nhắn', style: TextStyle(fontWeight: FontWeight.w700)),
                        ],
                        Text(r['reason']),
                        if (r['message_id'] != null)
                          Text(r['reported_message']?['body'] ?? 'Tin nhắn đã được gỡ.'),
                        if (r['reported_message']?['image_path'] case final String path)
                          TextButton.icon(
                            onPressed: () => openPassyMedia(context, 'chat-attachments', path, private: true),
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('Xem ảnh được báo cáo'),
                          ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (r['message_id'] == null)
                              FilledButton(
                                onPressed: () => resolve(r['id'], true),
                                child: const PassyText('Ẩn tin vi phạm'),
                              ),
                            TextButton(
                              onPressed: () => resolve(r['id'], false),
                              child: const PassyText('Đóng báo cáo'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
  );
}
