part of 'passy_admin.dart';

/// Lý do giám sát, hỏi một lần cho mỗi phiên làm việc. Máy chủ vẫn ghi nhật ký
/// mỗi lần mở danh sách và mỗi cuộc chat (gom 30 phút).
String? _monitorReason;

const _supportBlue = Color(0xFF1E6FD9);
const _supportSoft = Color(0xFFE8F1FD);

Future<String?> _askMonitorReason(BuildContext context) async {
  final controller = TextEditingController();
  const quick = ['Giám sát giai đoạn thử nghiệm', 'Hỗ trợ giao dịch', 'Xử lý khiếu nại hoặc báo cáo'];
  final result = await showDialog<String>(context: context, builder: (c) => StatefulBuilder(
    builder: (c, setDialog) => AlertDialog(
      title: const Text('Lý do xem hội thoại'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Lý do được ghi vào nhật ký quản trị cho mỗi cuộc trò chuyện bạn mở. Chỉ hỏi một lần trong phiên này.',
          style: TextStyle(fontSize: 13, color: muted)),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final q in quick) ActionChip(label: Text(q), onPressed: () => setDialog(() => controller.text = q)),
        ]),
        const SizedBox(height: 8),
        TextField(controller: controller, maxLength: 300, autofocus: true,
          decoration: const InputDecoration(labelText: 'Lý do (ít nhất 5 ký tự)'),
          onChanged: (_) => setDialog(() {})),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
        FilledButton(
          onPressed: controller.text.trim().length < 5 ? null : () => Navigator.pop(c, controller.text.trim()),
          child: const Text('Xem hội thoại')),
      ],
    ),
  ));
  controller.dispose();
  return result;
}

/// Giám sát hội thoại: danh sách cuộc chat mới nhất và màn chat của hai bên,
/// quản trị viên có thể nhắn vào dưới tên "Passy hỗ trợ".
class AdminChatMonitor extends StatefulWidget {
  const AdminChatMonitor({super.key, this.initialThread, this.onUnreadChanged});
  final String? initialThread;
  final VoidCallback? onUnreadChanged;
  @override
  State<AdminChatMonitor> createState() => _AdminChatMonitorState();
}

class _AdminChatMonitorState extends State<AdminChatMonitor> {
  List<Map<String, dynamic>> items = [];
  int unread = 0, page = 0;
  String mode = 'all', view = 'all', query = '';
  bool loading = true;
  String? error, selected;
  RealtimeChannel? channel;
  Timer? poll, pending;
  final threads = <String, GlobalKey<_AdminChatThreadState>>{};

  @override
  void initState() {
    super.initState();
    selected = widget.initialThread;
    WidgetsBinding.instance.addPostFrameCallback((_) => start());
  }

  @override
  void dispose() {
    poll?.cancel();
    pending?.cancel();
    if (channel != null) unawaited(db.removeChannel(channel!));
    super.dispose();
  }

  Future<void> start() async {
    if (_monitorReason == null) {
      final reason = await _askMonitorReason(context);
      if (!mounted) return;
      if (reason == null) {
        setState(() { loading = false; error = 'Cần ghi lý do để xem hội thoại.'; });
        return;
      }
      _monitorReason = reason;
    }
    setState(() { error = null; loading = true; });
    await Future.wait([load(), loadAlerts()]);
    subscribe();
    poll ??= Timer.periodic(const Duration(seconds: 30), (_) { if (passyVisible) unawaited(load()); });
    final first = selected;
    if (first != null && mounted && !wide) {
      selected = null;
      openThread(first);
    }
  }

  bool get wide => MediaQuery.sizeOf(context).width >= 1100;

  void subscribe() {
    if (channel != null) return;
    channel = db.channel('staff-chat-${db.auth.currentUser?.id}-${DateTime.now().millisecondsSinceEpoch}')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'staff_chat_activity',
        callback: (payload) {
          final id = payload.newRecord['conversation_id'] ?? payload.oldRecord['conversation_id'];
          if (id is String) threads[id]?.currentState?.refresh(quiet: true);
          pending?.cancel();
          pending = Timer(const Duration(milliseconds: 600), () => unawaited(load()));
        })
      ..subscribe();
  }

  Future<void> load() async {
    final reason = _monitorReason;
    if (reason == null) return;
    try {
      final result = Map<String, dynamic>.from(await db.rpc('staff_chat_inbox', params: {
        'reason': reason, 'page_no': page, 'search_term': query, 'view_mode': view,
      }) as Map);
      if (!mounted) return;
      final before = unread;
      setState(() {
        items = [for (final r in result['items'] as List? ?? const []) Map<String, dynamic>.from(r as Map)];
        unread = (result['unread'] as num?)?.toInt() ?? 0;
        loading = false;
        error = null;
      });
      if (before != unread) widget.onUnreadChanged?.call();
    } catch (e, trace) {
      reportPassyError(e, trace, 'admin_chat:load');
      if (mounted) setState(() { loading = false; error = friendly(e); });
    }
  }

  Future<void> loadAlerts() async {
    try {
      final r = await db.rpc('staff_chat_alerts') as Map;
      if (mounted) setState(() => mode = '${r['mode'] ?? 'all'}');
    } catch (e, trace) { reportPassyError(e, trace, 'admin_chat:alerts'); }
  }

  Future<void> setAlerts({String? newMode, bool markAll = false}) async {
    try {
      final r = await db.rpc('set_staff_chat_alerts', params: {'mode': newMode, 'mark_all_seen': markAll}) as Map;
      if (!mounted) return;
      setState(() => mode = '${r['mode'] ?? mode}');
      notice(context, markAll ? 'Đã đánh dấu đã xem tất cả.' : 'Thông báo: ${chatAlertModes[mode]}');
      await load();
      widget.onUnreadChanged?.call();
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  void openThread(String id) {
    if (wide) {
      setState(() => selected = id);
      return;
    }
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Hội thoại')),
      body: AdminChatThread(key: threads.putIfAbsent(id, () => GlobalKey<_AdminChatThreadState>()), id: id, onChanged: () => unawaited(load())),
    ))).then((_) { threads.remove(id); if (mounted) unawaited(load()); });
  }

  Widget filterBar() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
    child: Column(children: [
      Row(children: [
        Expanded(child: TextField(
          decoration: const InputDecoration(hintText: 'Tìm theo tên hoặc tin đăng', prefixIcon: Icon(Icons.search), isDense: true),
          textInputAction: TextInputAction.search,
          onSubmitted: (v) { query = v.trim(); page = 0; unawaited(load()); },
        )),
        PopupMenuButton<String>(
          tooltip: 'Thông báo tin nhắn',
          icon: Icon(mode == 'off' ? Icons.notifications_off_outlined : Icons.notifications_active_outlined),
          onSelected: (v) => v == 'seen' ? setAlerts(markAll: true) : setAlerts(newMode: v),
          itemBuilder: (_) => [
            const PopupMenuItem(enabled: false, child: Text('Thông báo đẩy khi có tin mới', style: TextStyle(fontWeight: FontWeight.w700))),
            for (final e in chatAlertModes.entries) CheckedPopupMenuItem(value: e.key, checked: mode == e.key, child: Text(e.value)),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'seen', child: Text('Đánh dấu đã xem tất cả')),
          ],
        ),
      ]),
      const SizedBox(height: 8),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final f in [('all', 'Tất cả'), ('unread', unread > 0 ? 'Chưa xem ($unread)' : 'Chưa xem'), ('waiting', 'Chờ trả lời')])
          Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(
            label: Text(f.$2), selected: view == f.$1,
            onSelected: (_) { setState(() { view = f.$1; page = 0; }); unawaited(load()); })),
      ])),
    ]),
  );

  Widget tile(Map<String, dynamic> row) {
    final buyer = Map.from(row['buyer'] as Map), seller = Map.from(row['seller'] as Map);
    final listing = Map.from(row['listing'] as Map);
    final last = row['last'] as Map?;
    final at = DateTime.tryParse('${row['last_at']}');
    final isUnread = row['unread'] == true;
    final who = switch (last?['role']) { 'buyer' => buyer['name'], 'seller' => seller['name'], _ => supportName };
    final now = DateTime.now();
    return Material(
      color: selected == row['id'] ? brandSoft : Colors.white,
      child: InkWell(
        onTap: () => openThread('${row['id']}'),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Row(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(borderRadius: BorderRadius.circular(8), child: ListingImage(path: '${listing['image_path'] ?? ''}', size: 52)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${buyer['name']} ↔ ${seller['name']}', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: isUnread ? FontWeight.w800 : FontWeight.w600, color: ink))),
              if (at != null) Text(vnShortStamp(at, now), style: TextStyle(fontSize: 12, color: isUnread ? brand : muted)),
            ]),
            Text('${listing['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: muted)),
            const SizedBox(height: 2),
            Row(children: [
              Expanded(child: Text(last == null ? 'Chưa có tin nhắn' : '$who: ${last['body'] ?? ''}',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: isUnread ? ink : muted, fontWeight: isUnread ? FontWeight.w600 : FontWeight.w400))),
              if (isUnread) Container(width: 9, height: 9, margin: const EdgeInsets.only(left: 6),
                decoration: const BoxDecoration(color: brand, shape: BoxShape.circle)),
            ]),
            if (row['waiting'] == true && at != null) Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFFFFF4E0), borderRadius: BorderRadius.circular(6)),
                child: Text(waitingLabel(now.difference(at)), style: const TextStyle(fontSize: 11, color: Color(0xFFB26A00), fontWeight: FontWeight.w600)),
              )),
          ])),
        ])),
      ),
    );
  }

  Widget list() {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(error!, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      FilledButton(onPressed: start, child: const Text('Thử lại')),
    ])));
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(children: [
        if (items.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Không có cuộc trò chuyện phù hợp.', textAlign: TextAlign.center)),
        for (final row in items) ...[tile(row), const Divider(height: 1, color: line)],
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: page == 0 ? null : () { page--; unawaited(load()); }, icon: const Icon(Icons.chevron_left)),
          Text('Trang ${page + 1}'),
          IconButton(onPressed: items.length < 30 ? null : () { page++; unawaited(load()); }, icon: const Icon(Icons.chevron_right)),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = Container(color: Colors.white, child: Column(children: [filterBar(), const Divider(height: 1, color: line), Expanded(child: list())]));
    if (!wide) return left;
    final id = selected;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: 380, child: left),
      const VerticalDivider(width: 1, color: line),
      Expanded(child: id == null || _monitorReason == null
        ? const Center(child: Text('Chọn một cuộc trò chuyện để xem.', style: TextStyle(color: muted)))
        : AdminChatThread(key: threads.putIfAbsent(id, () => GlobalKey<_AdminChatThreadState>()), id: id, onChanged: () => unawaited(load()))),
    ]);
  }
}

/// Màn chat của hai bên nhìn từ phía quản trị: người mua bên trái, người bán bên phải,
/// tin của Passy hỗ trợ ở giữa.
class AdminChatThread extends StatefulWidget {
  const AdminChatThread({super.key, required this.id, this.onChanged});
  final String id;
  final VoidCallback? onChanged;
  @override
  State<AdminChatThread> createState() => _AdminChatThreadState();
}

class _AdminChatThreadState extends State<AdminChatThread> {
  Map<String, dynamic>? conversation;
  List<Map<String, dynamic>> messages = []; // mới nhất trước
  bool loading = true, sending = false, canReply = false, older = false;
  int hidden = 0;
  String? error;
  Timer? poll;
  final input = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
    poll = Timer.periodic(const Duration(seconds: 20), (_) { if (passyVisible) unawaited(refresh(quiet: true)); });
  }

  @override
  void dispose() { poll?.cancel(); input.dispose(); super.dispose(); }

  Future<void> refresh({bool quiet = false}) async {
    final reason = _monitorReason;
    if (reason == null) return;
    if (!quiet && mounted) setState(() => loading = true);
    try {
      final r = Map<String, dynamic>.from(await db.rpc('staff_chat_thread', params: {'target': widget.id, 'reason': reason}) as Map);
      if (!mounted) return;
      final rows = [for (final m in r['messages'] as List? ?? const []) Map<String, dynamic>.from(m as Map)];
      setState(() {
        conversation = Map<String, dynamic>.from(r['conversation'] as Map);
        hidden = (conversation!['hidden_before_notice'] as num?)?.toInt() ?? 0;
        canReply = r['can_reply'] == true;
        // Giữ các tin cũ đã tải thêm.
        final known = {for (final m in rows) m['id']};
        messages = [...rows, ...messages.where((m) => !known.contains(m['id']) && rows.isNotEmpty &&
            '${m['created_at']}'.compareTo('${rows.last['created_at']}') < 0)];
        older = rows.length >= 200;
        loading = false;
        error = null;
      });
      widget.onChanged?.call();
    } catch (e, trace) {
      reportPassyError(e, trace, 'admin_chat:thread');
      if (mounted) setState(() { loading = false; error = friendly(e); });
    }
  }

  Future<void> loadOlder() async {
    if (messages.isEmpty) return;
    try {
      final r = await db.rpc('staff_chat_thread', params: {
        'target': widget.id, 'reason': _monitorReason, 'before': messages.last['created_at']}) as Map;
      final rows = [for (final m in r['messages'] as List? ?? const []) Map<String, dynamic>.from(m as Map)];
      if (mounted) setState(() { messages = [...messages, ...rows]; older = rows.length >= 200; });
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      final saved = Map<String, dynamic>.from(await db.rpc('staff_chat_reply', params: {
        'target': widget.id, 'body': text, 'reason': _monitorReason}) as Map);
      if (!mounted) return;
      input.clear();
      setState(() => messages = [saved, ...messages]);
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Map get buyer => conversation?['buyer'] as Map? ?? const {};
  Map get seller => conversation?['seller'] as Map? ?? const {};

  Widget header() {
    final listing = Map.from(conversation!['listing'] as Map);
    Widget person(Map who, String role, {bool right = false}) => Expanded(child: InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MemberPage(id: '${who['id']}', name: '${who['name']}'))),
      child: Row(mainAxisAlignment: right ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
        if (!right) Avatar(name: '${who['name']}', size: 30, path: who['avatar'] as String?),
        if (!right) const SizedBox(width: 6),
        Flexible(child: Column(crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
          Text('${who['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          Text(role, style: const TextStyle(fontSize: 11, color: muted)),
        ])),
        if (right) const SizedBox(width: 6),
        if (right) Avatar(name: '${who['name']}', size: 30, path: who['avatar'] as String?),
      ]),
    ));
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(children: [
        InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ListingLink(id: '${listing['id']}'))),
          child: Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(8), child: ListingImage(path: '${listing['image_path'] ?? ''}', size: 44)),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${listing['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(money(listing['price'] ?? 0), style: const TextStyle(fontWeight: FontWeight.w800)),
            ])),
            StatusBadge('${listing['status']}'),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [person(buyer, 'Người mua'), const Icon(Icons.swap_horiz, color: muted, size: 18), person(seller, 'Người bán', right: true)]),
      ]),
    );
  }

  Widget bubble(Map<String, dynamic> m, bool showName) {
    final role = '${m['role']}';
    final staff = role == 'staff', fromSeller = role == 'seller';
    final at = DateTime.tryParse('${m['created_at']}');
    final reply = m['reply_to_id'] == null ? null : messages.where((x) => x['id'] == m['reply_to_id']).firstOrNull;
    final who = staff ? supportName : fromSeller ? '${seller['name']}' : '${buyer['name']}';
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (staff) Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.verified, size: 14, color: _supportBlue),
        const SizedBox(width: 4),
        Text(m['staff_name'] == null ? supportName : '$supportName · ${m['staff_name']}',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _supportBlue)),
      ]),
      if (reply != null) Container(
        margin: const EdgeInsets.only(bottom: 4, top: 2),
        padding: const EdgeInsets.all(6),
        decoration: const BoxDecoration(color: Colors.white54, border: Border(left: BorderSide(color: brand, width: 2))),
        child: Text('${reply['body'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: muted)),
      ),
      if (m['image_path'] != null) const Padding(
        padding: EdgeInsets.only(bottom: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.image_outlined, size: 16, color: muted), SizedBox(width: 4),
          Text('Ảnh đính kèm', style: TextStyle(fontSize: 13, color: muted, fontStyle: FontStyle.italic)),
        ]),
      ),
      if ('${m['body'] ?? ''}'.isNotEmpty && !(m['image_path'] != null && '${m['body']}'.startsWith('📷')))
        SelectableText('${m['body']}', style: const TextStyle(fontSize: 15, height: 1.35, color: ink)),
      if (at != null) Align(alignment: Alignment.bottomRight,
        child: Text(vnClock(at), style: const TextStyle(fontSize: 10, color: muted))),
    ]);
    final box = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: staff ? 520 : 420),
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 7, 11, 6),
        decoration: BoxDecoration(
          color: staff ? _supportSoft : fromSeller ? brandSoft : soft,
          borderRadius: BorderRadius.circular(13),
          border: staff ? Border.all(color: _supportBlue.withValues(alpha: .35)) : null,
        ),
        child: body,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: staff ? CrossAxisAlignment.center : fromSeller ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (showName && !staff) Padding(
            padding: const EdgeInsets.only(bottom: 2, left: 4, right: 4),
            child: Text('$who · ${fromSeller ? 'Người bán' : 'Người mua'}', style: const TextStyle(fontSize: 11, color: muted)),
          ),
          box,
        ],
      ),
    );
  }

  List<Widget> timeline() {
    final out = <Widget>[];
    final now = DateTime.now();
    DateTime? day;
    String? lastRole;
    for (final m in messages.reversed) {
      final at = DateTime.tryParse('${m['created_at']}');
      if (at != null && (day == null || !sameVnDay(day, at))) {
        day = at;
        lastRole = null;
        out.add(Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Center(child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(color: line, borderRadius: BorderRadius.circular(10)),
          child: Text(vnDayLabel(at, now), style: const TextStyle(fontSize: 11, color: muted)),
        ))));
      }
      out.add(bubble(m, lastRole != m['role']));
      lastRole = '${m['role']}';
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    if (loading && conversation == null) return const Center(child: CircularProgressIndicator());
    if (error != null && conversation == null) return Center(child: TextButton(onPressed: refresh, child: Text('$error · Thử lại')));
    final items = timeline();
    return Container(color: const Color(0xFFFAFAFB), child: Column(children: [
      header(),
      const Divider(height: 1, color: line),
      Container(
        width: double.infinity,
        color: _supportSoft,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Text(
          'Bạn đang xem với quyền quản trị. Giờ hiển thị theo giờ Việt Nam. Lần mở này được ghi vào nhật ký.'
          '${hidden > 0 ? ' $hidden tin gửi trước khi có thông báo quyền xem nên không hiện.' : ''}',
          style: const TextStyle(fontSize: 12, color: _supportBlue)),
      ),
      Expanded(child: ListView(
        reverse: true,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        children: [
          ...items.reversed,
          if (older) Center(child: TextButton(onPressed: loadOlder, child: const Text('Xem tin cũ hơn'))),
          if (messages.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Chưa có tin nhắn.', textAlign: TextAlign.center, style: TextStyle(color: muted))),
        ],
      )),
      if (canReply) Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
        child: SafeArea(top: false, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: TextField(
            controller: input, minLines: 1, maxLines: 5, maxLength: 2000,
            decoration: const InputDecoration(
              hintText: 'Nhắn với tên Passy hỗ trợ (người mua và người bán đều thấy)',
              counterText: '', isDense: true),
          )),
          const SizedBox(width: 6),
          IconButton.filled(
            tooltip: 'Gửi dưới tên Passy hỗ trợ',
            onPressed: sending ? null : send,
            style: IconButton.styleFrom(backgroundColor: _supportBlue),
            icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send),
          ),
        ])),
      )
      else const Padding(
        padding: EdgeInsets.all(10),
        child: Text('Tài khoản này chỉ được xem, chưa có quyền trả lời hội thoại.', style: TextStyle(fontSize: 12, color: muted)),
      ),
    ]));
  }
}
