part of 'cloud_app.dart';

class Chat extends StatefulWidget {
  const Chat({
    super.key,
    required this.thread,
    this.onRead,
    this.onLatestRead,
    this.onMeetingRead,
    this.draft = '',
  }) : preview = false;

  const Chat.preview({super.key})
    : preview = true,
      thread = const {
        'id': 'preview',
        'buyer_id': 'preview-self',
        'listings': {'title': 'Đèn bàn gỗ', 'price': 350000},
      },
      onRead = null,
      onLatestRead = null,
      onMeetingRead = null,
      draft = '';

  final Map<String, dynamic> thread;
  final VoidCallback? onRead, onMeetingRead;
  final ValueChanged<String>? onLatestRead;
  final String draft;
  final bool preview;

  @override
  State<Chat> createState() => _Chat();
}

class _Chat extends State<Chat> {
  static const _imageBody = '📷 Hình ảnh';
  static const _reactionOptions = {
    '👍': 'Thích',
    '❤️': 'Yêu thích',
    '😂': 'Vui',
    '😮': 'Ngạc nhiên',
    '😢': 'Buồn',
    '🙏': 'Cảm ơn',
  };
  static const _composerEmojis = [
    '🙂',
    '👋',
    '👍',
    '❤️',
    '😂',
    '🙏',
    '🎉',
    '📍',
    '✅',
    '✨',
  ];
  late final input = TextEditingController(text: widget.draft);
  final focus = FocusNode();
  final imageFutures = <String, Future<Uint8List>>{};
  final reactingMessages = <String>{};
  final previewImages = <String, Uint8List>{};
  List<Map<String, dynamic>> messages = [];
  Map<String, Map<String, dynamic>> quoted = {};
  Map<String, dynamic>? replyingTo;
  PassyMediaFile? pendingImage;
  LiveRefresh? live;
  bool sending = false;
  bool fetching = false;
  bool picking = false;
  Object? selectedMessage;
  bool? enhanced;
  String? error;
  int revision = 0;

  String? get actor =>
      widget.preview ? 'preview-self' : db.auth.currentUser?.id;
  String? counterpartName;
  String get counterpartRole => widget.thread['buyer_id'] == actor ? 'seller' : 'buyer';
  String? get counterpartId => widget.thread['${counterpartRole}_id'] as String?;
  String get displayName => capitalizeOpening(counterpartName ?? tr('Hàng xóm'));

  Future<void> loadCounterpart() async {
    final id = counterpartId;
    if (id == null || counterpartName != null) return;
    try {
      final profile = await db.from('profiles').select('name').eq('id', id).maybeSingle();
      final name = (profile?['name'] as String?)?.trim();
      if (mounted && counterpartId == id && name != null && name.isNotEmpty) {
        setState(() => counterpartName = name);
      }
    } catch (error, stack) {
      reportPassyError(error, stack, 'chat:91');
      // The conversation remains accessible using the default display name.
    }
  }

  String get threadId => widget.thread['id'] as String;
  bool get hasExtras => enhanced == true;

  @override
  void initState() {
    super.initState();
    if (!widget.preview) {
      final name = ((widget.thread[counterpartRole] as Map?)?['name'] as String?)?.trim();
      counterpartName = name?.isNotEmpty == true ? name : null;
      loadCounterpart();
    }
    if (widget.preview) {
      enhanced = true;
      messages = [
        {
          'id': 'preview-handover',
          'sender_id': 'preview-other',
          'body': 'Đèn vẫn sáng tốt. Bạn muốn ghé xem lúc nào?',
          'created_at': DateTime.now()
              .subtract(const Duration(minutes: 2))
              .toIso8601String(),
        },
        {
          'id': 'preview-greeting',
          'sender_id': 'preview-self',
          'body': 'Chào bạn! Đèn còn dùng tốt không?',
          'created_at': DateTime.now()
              .subtract(const Duration(minutes: 4))
              .toIso8601String(),
        },
      ];
      return;
    }
    unawaited(load());
    // New messages, reactions and appointment changes arrive through Realtime.
    // Without a Realtime connection the chat still refreshes every 6 seconds.
    live = LiveRefresh(
      name: 'chat',
      refresh: () async {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) await load();
      },
      tables: [
        LiveTable('messages', event: PostgresChangeEvent.insert,
            column: 'conversation_id', value: threadId),
        LiveTable('appointments', column: 'conversation_id', value: threadId),
        const LiveTable('message_reactions'),
      ],
      fallback: const Duration(seconds: 30),
      offline: const Duration(seconds: 6),
    )..start();
  }

  @override
  void dispose() {
    live?.dispose();
    focus.dispose();
    input.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> appointments = [];
  bool meetingBusy = false, chatLocked = false;
  bool reopenBusy = false;
  String? reopenState;

  Future<void> requestReopen() async {
    if (reopenBusy || reopenState != null) return;
    final reason = TextEditingController();
    final result = await showDialog<String>(context: context, builder: (dialog) =>
      AlertDialog(
        title: const PassyText('Yêu cầu mở lại trò chuyện'),
        content: TextField(controller: reason, maxLength: 500,
            decoration: InputDecoration(labelText: tr('Lý do'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const PassyText('Hủy')),
          FilledButton(onPressed: () {
            final value = reason.text.trim();
            if (value.length < 5) return;
            Navigator.pop(dialog, value);
          }, child: const PassyText('Gửi Passy')),
        ],
      ));
    reason.dispose();
    if (result == null || !mounted) return;
    setState(() => reopenBusy = true);
    try {
      if (!widget.preview) {
        await db.rpc('request_chat_reopen', params: {'target': threadId, 'explanation': result});
      }
      if (mounted) setState(() => reopenState = 'Đang chờ Passy duyệt');
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    } finally {
      if (mounted) setState(() => reopenBusy = false);
    }
  }

  bool get meetingSeller => widget.preview || actor == widget.thread['seller_id'];

  Future<void> proposeInChat([DateTime? time]) async {
    if (meetingBusy || !meetingSeller) return;
    if (appointments.any((row) => row['status'] == 'accepted' ||
        (row['status'] == 'proposed' && DateTime.parse(row['meet_at']).isAfter(DateTime.now())))) {
      notice(context, 'Cuộc trò chuyện đã có lịch hẹn đang mở.');
      return;
    }
    setState(() => meetingBusy = true);
    try {
      final choice = await pickMeeting(context, widget.thread, suggested: time,
          preview: widget.preview);
      if (choice == null || !mounted) return;
      if (widget.preview) {
        setState(() => appointments = [{
          'id': _messageId(), 'place': choice.place,
          'meet_at': choice.time.toIso8601String(),
          'created_at': DateTime.now().toIso8601String(),
          'status': 'proposed', 'proposer_id': actor,
        }, ...appointments]);
      } else {
        await db.rpc('propose_meeting', params: {
          'thread': threadId, 'location': choice.place,
          'meeting_time': choice.time.toUtc().toIso8601String(),
        });
        await refreshAppointments();
      }
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    } finally {
      if (mounted) setState(() => meetingBusy = false);
    }
  }

  Future<void> refreshAppointments() async {
    final uid = actor;
    if (widget.preview || uid == null) return;
    final rows = await db.from('appointments').select()
        .eq('conversation_id', threadId).order('created_at', ascending: false);
    final eligible = rows.any((row) {
      final ended = DateTime.tryParse(row['completed_at'] as String? ?? '');
      return ended != null && !ended.add(const Duration(hours: 24)).isAfter(DateTime.now());
    });
    final locked = eligible &&
        await db.rpc('conversation_chat_locked', params: {'target': threadId}) == true;
    final request = locked ? await db.from('chat_reopen_requests')
        .select('approved,decided_at').eq('conversation_id', threadId).maybeSingle() : null;
    if (!mounted || uid != actor) return;
    setState(() {
      appointments = rows;
      chatLocked = locked;
      reopenState = request == null ? null : request['decided_at'] == null
          ? 'Đang chờ Passy duyệt' : 'Passy đã từ chối yêu cầu';
    });
    if (ModalRoute.of(context)?.isCurrent ?? false) widget.onMeetingRead?.call();
  }

  Future<void> confirmHandover(Map<String, dynamic> meeting) async {
    if (meetingBusy) return;
    final confirmed = await showDialog<bool>(context: context, builder: (dialog) =>
      AlertDialog(
        title: const PassyText('Xác nhận đã giao dịch?'),
        content: PassyText(meetingSeller
            ? 'Chỉ xác nhận nếu bạn đã giao món cho người mua.'
            : 'Chỉ xác nhận nếu bạn đã nhận món từ người bán.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const PassyText('Quay lại')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const PassyText('Xác nhận')),
        ],
      ));
    if (confirmed == true && mounted) await respondInChat(meeting, 'complete');
  }

  Future<void> respondInChat(Map<String, dynamic> meeting, String action) async {
    if (meetingBusy) return;
    setState(() => meetingBusy = true);
    try {
      if (widget.preview) {
        final original = appointments.firstWhere((row) => row['id'] == meeting['id']);
        setState(() {
          switch (action) {
            case 'accept': original['status'] = 'accepted';
            case 'complete': original['seller_done'] = true;
            case 'preview_buyer_complete':
              original['buyer_done'] = true;
              original['status'] = 'completed';
            default: original['status'] = 'cancelled';
          }
        });
      } else {
        await db.rpc('respond_meeting', params: {'meeting': meeting['id'], 'action': action});
        await refreshAppointments();
      }
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    } finally {
      if (mounted) setState(() => meetingBusy = false);
    }
  }

  Widget meetingCard(Map<String, dynamic> meeting, {bool pinned = false}) {
    final at = DateTime.parse(meeting['meet_at']).toLocal();
    final future = at.isAfter(DateTime.now()) && meeting['preview_passed'] != true;
    final status = meeting['status'];
    final mine = meeting['proposer_id'] == actor;
    final done = meeting[meetingSeller ? 'seller_done' : 'buyer_done'] == true;
    final label = switch (status) {
      'accepted' => future ? 'Đã xác nhận lịch hẹn' : 'Hai bên đã giao dịch chưa?',
      'completed' => 'Giao dịch đã hoàn tất',
      'cancelled' => 'Đã hủy lịch hẹn',
      _ => future ? 'Chờ xác nhận lịch hẹn' : 'Lời hẹn đã hết hạn',
    };
    return Align(
      alignment: pinned ? Alignment.topCenter : mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              PassyText(label, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${MaterialLocalizations.of(context).formatMediumDate(at)} · '
                  '${TimeOfDay.fromDateTime(at).format(context)}'),
              Text((meeting['place'] as String).split('📍').first.trim(),
                  maxLines: pinned ? 1 : null, overflow: pinned ? TextOverflow.ellipsis : null),
              Wrap(spacing: 8, children: [
                if (status == 'proposed' && future && (!mine || widget.preview))
                  FilledButton(onPressed: meetingBusy ? null : () => respondInChat(meeting, 'accept'),
                      child: const PassyText('Đồng ý lịch hẹn')),
                if (status == 'accepted')
                  FilledButton(onPressed: meetingBusy || done ? null : () => confirmHandover(meeting),
                    child: PassyText(done ? 'Đã xác nhận · chờ bên kia'
                        : meetingSeller ? 'Đã giao món' : 'Đã nhận món')),
                if (widget.preview && status == 'accepted' && done)
                  TextButton(onPressed: () => respondInChat(meeting, 'preview_buyer_complete'),
                    child: const PassyText('Mô phỏng người mua đã nhận món')),
                if (status == 'accepted' || (status == 'proposed' && future))
                  TextButton(onPressed: meetingBusy ? null : () => respondInChat(meeting, 'cancel'),
                    child: PassyText(future ? 'Hủy hẹn' : 'Không giao dịch')),
                if (widget.preview && status == 'accepted' && future)
                  TextButton(onPressed: () => setState(() => appointments
                      .firstWhere((row) => row['id'] == meeting['id'])['preview_passed'] = true),
                    child: const PassyText('Mô phỏng qua giờ hẹn')),
                if (status == 'completed' && widget.preview && !chatLocked)
                  TextButton(onPressed: () => setState(() => chatLocked = true),
                    child: const PassyText('Mô phỏng sau 24 giờ')),
                if (status == 'completed' && !widget.preview)
                  TextButton(onPressed: () => showDialog<void>(context: context, builder: (_) => Dialog(
                      child: SizedBox(width: 640, height: 600, child: MeetingPage(thread: widget.thread)))),
                    child: const PassyText('Đánh giá giao dịch')),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> load() async {
    if (fetching || widget.preview || actor == null) return;
    fetching = true;
    final version = revision;
    final account = actor;
    try {
      final rows = await _loadRows();
      try {
        await refreshAppointments();
      } catch (error, stack) {
        reportPassyError(error, stack, 'chat:349');
        // An appointment fetch failure should not block chat messages.
      }
      final ids = rows.map((row) => row['id']).toSet();
      final missing = rows
          .map((row) => row['reply_to_id'])
          .whereType<String>()
          .where((id) => !ids.contains(id) && !quoted.containsKey(id))
          .toSet();
      final earlier = missing.isEmpty
          ? <Map<String, dynamic>>[]
          : await db
                .from('messages')
                .select('id,sender_id,body,image_path')
                .eq('conversation_id', threadId)
                .inFilter('id', missing.toList());
      if (!mounted || version != revision || account != actor) return;
      setState(() {
        messages = rows;
        quoted = {
          for (final row in rows)
            if (row['reply_to_id'] is String &&
                quoted.containsKey(row['reply_to_id']))
              row['reply_to_id'] as String: quoted[row['reply_to_id']]!,
          for (final row in earlier) row['id'] as String: row,
        };
        error = null;
      });
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        widget.onRead?.call();
        if (rows.firstOrNull?['id'] case final String id) widget.onLatestRead?.call(id);
      }
    } catch (e) {
      if (mounted && account == actor && version == revision) {
        setState(() => error = friendly(e));
      }
    } finally {
      fetching = false;
    }
  }

  Future<List<Map<String, dynamic>>> _loadRows() async {
    final extras = enhanced != false;
    try {
      final rows = await db
          .from('messages')
          .select(
            extras
                ? 'id,sender_id,body,created_at,reply_to_id,image_path,message_reactions(emoji,user_id)'
                : 'id,sender_id,body,created_at',
          )
          .eq('conversation_id', threadId)
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .limit(100);
      enhanced = extras;
      return rows;
    } on PostgrestException catch (e) {
      if (enhanced != null ||
          !const {'42703', 'PGRST200', 'PGRST204'}.contains(e.code))
        rethrow;
      enhanced = false;
      return _loadRows();
    }
  }

  String _messageId() {
    final random = Random.secure();
    String hex(int length) => List.generate(
      length,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    final variant = (8 + random.nextInt(4)).toRadixString(16);
    return '${hex(8)}-${hex(4)}-4${hex(3)}-$variant${hex(3)}-${hex(12)}';
  }

  Future<void> send() async {
    final raw = input.text.trim();
    final media = pendingImage;
    final account = actor;
    if (chatLocked || sending ||
        account == null ||
        (raw.isEmpty && media == null) ||
        raw.length > 2000)
      return;
    final id = _messageId();
    final reply = replyingTo;
    final path = media == null
        ? null
        : '$threadId/$account/$id.${media.mime.split('/').last}';
    final body = raw.isEmpty ? _imageBody : capitalizeOpening(raw);
    final row = <String, dynamic>{
      'id': id,
      'conversation_id': threadId,
      'sender_id': account,
      'body': body,
      'admin_notice_shown': true,
      if (reply != null) 'reply_to_id': reply['id'],
      if (path != null) 'image_path': path,
    };
    setState(() => sending = true);
    var uploaded = false;
    try {
      if (widget.preview) {
        if (path != null) previewImages[path] = media!.bytes;
        _finishSend(
          {...row, 'created_at': DateTime.now().toIso8601String()},
          raw,
          reply,
          media,
        );
        return;
      }
      if (path != null) {
        await db.storage
            .from('chat-attachments')
            .uploadBinary(
              path,
              media!.bytes,
              fileOptions: passyUploadOptions(media.mime),
            );
        uploaded = true;
      }
      if (actor != account)
        throw const AuthException('Tài khoản đăng nhập đã thay đổi.');
      final saved = await db.from('messages').insert(row).select().single();
      if (mounted && actor == account) _finishSend(saved, raw, reply, media);
    } catch (e) {
      if (!widget.preview && actor == account) {
        // A response can fail after a successful insert. Read by ID before
        // treating the upload as an unused draft.
        try {
          final saved = await db
              .from('messages')
              .select()
              .eq('conversation_id', threadId)
              .eq('id', id)
              .maybeSingle();
          if (saved != null) {
            if (mounted && actor == account)
              _finishSend(saved, raw, reply, media);
            return;
          }
          if (uploaded && path != null && e is PostgrestException) {
            await db.storage.from('chat-attachments').remove([path]);
          }
        } catch (error, stack) {
          reportPassyError(error, stack, 'chat:495');
          // Keep the photo if the status of the message is uncertain.
        }
      }
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  void _finishSend(
    Map<String, dynamic> row,
    String raw,
    Map<String, dynamic>? reply,
    PassyMediaFile? media,
  ) {
    revision++;
    if (input.text.trim() == raw) input.clear();
    setState(() {
      messages = [
        row,
        ...messages.where((existing) => existing['id'] != row['id']),
      ];
      if (identical(replyingTo, reply)) replyingTo = null;
      if (pendingImage == media) pendingImage = null;
      error = null;
    });
    if (!widget.preview) {
      unawaited(offerPassyNotifications(context,
          'Bật thông báo để biết ngay khi người kia trả lời, kể cả khi bạn đã đóng trang.'));
    }
  }

  Future<void> _pickImage() async {
    if (picking || sending || !hasExtras) return;
    setState(() => picking = true);
    try {
      final selection = await pickMixedPassyMedia(limit: 1, imagesOnly: true);
      if (!mounted) return;
      if (selection.files.isNotEmpty) {
        setState(() => pendingImage = selection.files.first);
      } else if (selection.notice != null) {
        notice(context, selection.notice!);
      }
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  List<Map<String, dynamic>> _reactions(Map<String, dynamic> message) =>
      (message['message_reactions'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

  Future<void> _react(Map<String, dynamic> message, [String? choice]) async {
    final account = actor;
    if (!hasExtras || account == null) return;
    final emoji =
        choice ??
        await _emojiPicker(
          _reactionOptions.keys.toList(),
          labels: _reactionOptions,
        );
    if (!mounted || actor != account || emoji == null) return;
    final id = message['id'] as String;
    if (!reactingMessages.add(id)) return;
    final latest = messages.where((row) => row['id'] == id).firstOrNull;
    final remove = _reactions(latest ?? message)
        .any((row) => row['user_id'] == account && row['emoji'] == emoji);
    try {
      if (!widget.preview) {
        final table = db.from('message_reactions');
        if (remove) {
          await table.delete().eq('message_id', id).eq('user_id', account);
        } else {
          await table.upsert({
            'message_id': id,
            'user_id': account,
            'emoji': emoji,
          }, onConflict: 'message_id,user_id');
        }
      }
      if (!mounted || actor != account) return;
      revision++;
      setState(() {
        messages = [
          for (final row in messages)
            if (row['id'] == id)
              {
                ...row,
                'message_reactions': [
                  ..._reactions(row)
                      .where((reaction) => reaction['user_id'] != account),
                  if (!remove) {'user_id': account, 'emoji': emoji},
                ],
              }
            else
              row,
        ];
      });
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      reactingMessages.remove(id);
    }
  }

  Future<String?> _emojiPicker(
    List<String> emojis, {
    Map<String, String>? labels,
  }) {
    focus.unfocus();
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                labels == null ? 'Chọn emoji' : 'Bày tỏ cảm xúc',
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                children: [
                  for (final emoji in emojis)
                    IconButton(
                      tooltip: labels?[emoji] ?? emoji,
                      onPressed: () => Navigator.pop(sheet, emoji),
                      icon: Text(emoji, style: const TextStyle(fontSize: 25)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _insertAtCursor(String value) {
    final current = input.value;
    final start = current.selection.isValid
        ? current.selection.start
        : current.text.length;
    final end = current.selection.isValid ? current.selection.end : start;
    final text = current.text.replaceRange(start, end, value);
    if (text.length > 2000) return;
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + value.length),
    );
    focus.requestFocus();
  }

  String _quote(Map<String, dynamic> message) {
    if (message['image_path'] != null && message['body'] == _imageBody)
      return 'Hình ảnh';
    return capitalizeOpening(message['body'] as String? ?? '');
  }

  Future<void> _report(Map<String, dynamic> message) async {
    final account = actor;
    if (!hasExtras || account == null || message['sender_id'] == account)
      return;
    const reasons = [
      'Nghi ngờ lừa đảo',
      'Tin nhắn quấy rối',
      'Nội dung không phù hợp',
    ];
    final reason = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Báo cáo tin nhắn'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              _quote(message),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          for (final value in reasons)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, value),
              child: Text(value),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Hủy'),
          ),
        ],
      ),
    );
    if (!mounted || actor != account || reason == null) return;
    try {
      if (!widget.preview) {
        await db.from('reports').insert({
          'reporter_id': account,
          'listing_id': widget.thread['listing_id'],
          'message_id': message['id'],
          'reason': reason,
        });
      }
      if (mounted)
        notice(
          context,
          widget.preview
              ? 'Đã ghi nhận báo cáo trong bản thử.'
              : 'Đã gửi báo cáo tin nhắn.',
        );
    } on PostgrestException catch (e) {
      if (mounted)
        notice(
          context,
          e.code == '23505' ? 'Bạn đã báo cáo tin nhắn này.' : friendly(e),
        );
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  void _messageAction(String action, Map<String, dynamic> message) {
    switch (action) {
      case 'reply':
        setState(() => replyingTo = message);
        focus.requestFocus();
      case 'reaction':
        unawaited(_react(message));
      case 'copy':
        unawaited(Clipboard.setData(ClipboardData(text: _quote(message))));
        notice(context, 'Đã sao chép tin nhắn.');
      case 'report':
        unawaited(_report(message));
    }
  }

  Future<Uint8List> _image(String path) => imageFutures.putIfAbsent(
    path,
    () => widget.preview
        ? Future.value(previewImages[path]!)
        : db.storage.from('chat-attachments').download(path),
  );

  Widget _attachment(String path, bool mine) => FutureBuilder<Uint8List>(
    future: _image(path),
    builder: (context, result) {
      if (result.hasError) {
        return TextButton.icon(
          onPressed: () => setState(() => imageFutures.remove(path)),
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Tải lại ảnh'),
        );
      }
      if (!result.hasData) {
        return const SizedBox(
          width: 190,
          height: 120,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final bytes = result.requireData;
      return InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (dialog) => Dialog(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(dialog).height * .85,
              ),
              child: InteractiveViewer(
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  semanticLabel: 'Ảnh tin nhắn',
                ),
              ),
            ),
          ),
        ),
        borderRadius: BorderRadius.circular(12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            bytes,
            width: 235,
            fit: BoxFit.contain,
            semanticLabel: 'Mở ảnh tin nhắn',
            errorBuilder: (_, _, _) => Text(
              'Ảnh không hợp lệ',
              style: TextStyle(color: mine ? Colors.white : ink),
            ),
          ),
        ),
      );
    },
  );

  Widget _messageTile(Map<String, dynamic> message, double maxWidth) {
    final mine = message['sender_id'] == actor;
    final body = capitalizeOpening(message['body'] as String? ?? '');
    final meetingHint = widget.preview || actor == widget.thread['seller_id']
        ? meetingTimeFromMessage(body, DateTime.now()) : null;
    final attachment = message['image_path'] as String?;
    final reply = message['reply_to_id'];
    final prior =
        messages.where((row) => row['id'] == reply).firstOrNull ??
        quoted[reply];
    final reactions = <String, int>{};
    for (final reaction in _reactions(message)) {
      final emoji = reaction['emoji'] as String? ?? '';
      if (emoji.isNotEmpty)
        reactions.update(emoji, (count) => count + 1, ifAbsent: () => 1);
    }
    final id = message['id'];
    final selected = selectedMessage == id;
    final sentAt = DateTime.tryParse('${message['created_at']}')?.toLocal();
    final clock = sentAt == null
        ? null
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(sentAt),
            alwaysUse24HourFormat: true,
          );
    final hasBody =
        body.isNotEmpty && (attachment == null || body != _imageBody);
    void select() => setState(() => selectedMessage = selected ? null : id);
    final actions = SizedBox(
      width: 40,
      child: selected
          ? PopupMenuButton<String>(
              tooltip: 'Thao tác tin nhắn',
              icon: const Icon(Icons.more_horiz, size: 20, color: muted),
              onSelected: (action) => _messageAction(action, message),
              itemBuilder: (_) => [
                if (hasExtras)
                  const PopupMenuItem(value: 'reply', child: Text('Trả lời')),
                if (hasExtras)
                  const PopupMenuItem(
                    value: 'reaction',
                    child: Text('Bày tỏ cảm xúc'),
                  ),
                const PopupMenuItem(value: 'copy', child: Text('Sao chép')),
                if (hasExtras && !mine)
                  const PopupMenuItem(
                    value: 'report',
                    child: Text('Báo cáo tin nhắn'),
                  ),
              ],
            )
          : null,
    );
    final radius = BorderRadius.circular(13);
    final bubble = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomRight,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: hasExtras ? 11 : 0),
            child: Material(
              color: mine ? brandSoft : soft,
              borderRadius: radius,
              child: InkWell(
                borderRadius: radius,
                onTap: select,
                onLongPress: select,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(11, 7, 11, hasExtras ? 13 : 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (reply != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 5),
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            border: Border(
                              left: BorderSide(color: brand, width: 2),
                            ),
                            color: Colors.white54,
                          ),
                          child: Text(
                            prior == null ? 'Tin nhắn trước đó' : _quote(prior),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                      if (attachment != null) _attachment(attachment, false),
                      if (hasBody || clock != null)
                        Padding(
                          padding: EdgeInsets.only(
                            top: attachment == null ? 0 : 4,
                          ),
                          child: Wrap(
                            spacing: 9,
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.end,
                            children: [
                              if (hasBody)
                                Text(
                                  body,
                                  style: const TextStyle(
                                    color: ink,
                                    fontSize: 15,
                                    height: 1.35,
                                  ),
                                ),
                              if (clock != null)
                                Tooltip(
                                  message: MaterialLocalizations.of(context)
                                      .formatMediumDate(sentAt!),
                                  child: Text(
                                    clock,
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 10,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (meetingHint != null)
                        TextButton.icon(
                          icon: const Icon(Icons.event_available_outlined, size: 16),
                          label: const PassyText('Tạo lịch hẹn'),
                          onPressed: meetingBusy ? null : () => proposeInChat(meetingHint),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (hasExtras)
            Positioned(
              bottom: 0,
              right: 3,
              child: _ChatReactionButton(
                reactions: reactions,
                active: _reactions(
                  message,
                ).any((row) => row['user_id'] == actor && row['emoji'] == '❤️'),
                onChoose: (emoji) => unawaited(_react(message, emoji)),
                onPicker: () => unawaited(_react(message)),
                options: _reactionOptions,
              ),
            ),
        ],
      ),
    );
    return Padding(
      key: ValueKey(id),
      padding: EdgeInsets.only(bottom: 5),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: mine ? [actions, bubble] : [bubble, actions],
        ),
      ),
    );
  }

  Widget _listingHeader() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        InkWell(
          onTap: widget.preview ? null : () => openChatListing(context, widget.thread),
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
          width: 44,
          height: 44,
          child: widget.preview
              ? const Icon(Icons.light_outlined, color: brand)
              : ListingImage(
                  path: widget.thread['listings']?['image_path'] ?? '',
                  size: 44,
                ),
        ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                capitalizeOpening(widget.thread['listings']?['title'] ?? ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                money(widget.thread['listings']?['price'] ?? 0),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        if (!widget.preview) const InboxNotificationButton(hideWhenOn: true),
        if (meetingSeller)
          OutlinedButton.icon(
            onPressed: meetingBusy ? null : () => proposeInChat(),
            icon: const Icon(Icons.event_available_outlined, size: 17),
            label: const PassyText('Hẹn gặp'),
          ),
      ],
    ),
  );

  KeyEventResult _composerKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter) ||
        (input.value.composing.isValid && !input.value.composing.isCollapsed)) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      _insertAtCursor('\n');
    } else {
      unawaited(send());
    }
    return KeyEventResult.handled;
  }

  Widget _composer() {
    final buyer = widget.thread['buyer_id'] == actor;
    final suggestions = buyer
        ? [
            'Món này còn không bạn?',
            'Mình có thể xem thêm ảnh không?',
            'Mình có thể ghé lúc nào?',
          ]
        : [
            'Món này vẫn còn bạn nhé.',
            'Bạn muốn xem thêm ảnh phần nào?',
            'Bạn tiện gặp vào lúc nào?',
          ];
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: line)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final suggestion in suggestions)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          suggestion,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () => _insertAtCursor(suggestion),
                      ),
                    ),
                ],
              ),
            ),
            if (replyingTo case final reply?)
              Row(
                children: [
                  const Icon(Icons.reply, size: 17, color: muted),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Trả lời: ${_quote(reply)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Bỏ trả lời',
                    icon: const Icon(Icons.close),
                    onPressed: sending
                        ? null
                        : () => setState(() => replyingTo = null),
                  ),
                ],
              ),
            if (pendingImage case final image?)
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      image.bytes,
                      width: 54,
                      height: 54,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 7),
                  const Expanded(child: Text('Ảnh đính kèm')),
                  IconButton(
                    tooltip: 'Bỏ ảnh đính kèm',
                    icon: const Icon(Icons.close),
                    onPressed: sending
                        ? null
                        : () => setState(() => pendingImage = null),
                  ),
                ],
              ),
            Row(
              children: [
                if (hasExtras)
                  IconButton(
                    tooltip: 'Đính kèm ảnh',
                    icon: const Icon(Icons.image_outlined),
                    onPressed: picking || sending ? null : _pickImage,
                  ),
                Expanded(
                  child: Focus(
                    onKeyEvent: (_, event) => _composerKey(event),
                    child: TextField(
                      controller: input,
                      textCapitalization: TextCapitalization.sentences,
                      focusNode: focus,
                      maxLength: 2000,
                      maxLines: 4,
                      minLines: 1,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => unawaited(send()),
                      decoration: InputDecoration(
                        suffixIcon: IconButton(
                          tooltip: 'Chèn emoji',
                          icon: const Icon(
                            Icons.emoji_emotions_outlined,
                            size: 19,
                          ),
                          onPressed: () async {
                            final chosen = await _emojiPicker(_composerEmojis);
                            if (mounted && chosen != null)
                              _insertAtCursor(chosen);
                          },
                        ),
                        hintText: 'Nhập tin nhắn…',
                        counterText: '',
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                IconButton.filled(
                  tooltip: 'Gửi tin nhắn',
                  onPressed: sending ? null : send,
                  icon: sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pinnedMeeting = appointments.where((meeting) {
      final status = meeting['status'];
      return status == 'accepted' || status == 'completed' ||
          (status == 'proposed' && DateTime.parse(meeting['meet_at']).isAfter(DateTime.now()));
    }).firstOrNull;
    final timeline = [
      ...messages,
      for (final appointment in appointments) {...appointment, 'is_appointment': true},
    ]..sort((a, b) => ('${b['created_at']}').compareTo('${a['created_at']}'));
    return Scaffold(
    appBar: AppBar(
      title: widget.preview
          ? const PassyText('Trò chuyện thử')
          : InkWell(
              onTap: counterpartId == null ? null : () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => MemberPage(id: counterpartId!, name: displayName)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Avatar(name: displayName, size: 32),
                  const SizedBox(width: 8),
                  Flexible(child: Text(displayName, overflow: TextOverflow.ellipsis)),
                  const Icon(Icons.chevron_right, size: 16),
                ],
              ),
            ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Column(
          children: [
            _listingHeader(),
            if (pinnedMeeting != null) meetingCard(pinnedMeeting, pinned: true),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: PassyText(
                widget.preview ? 'Dữ liệu mẫu chỉ lưu trong màn thử này.' : 'Passy có thể xem tin nhắn để hỗ trợ giao dịch và xử lý báo cáo.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: muted),
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: PassyText(
                  error!,
                  style: const TextStyle(color: Color(0xFFC62828)),
                ),
              ),
            Expanded(
              child: timeline.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(22),
                        child: PassyText(
                          'Hỏi tình trạng món đồ và hẹn giờ gặp. Đừng chuyển khoản trước khi xem hàng.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: muted, height: 1.5),
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (_, box) => ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                        itemCount: timeline.length,
                        itemBuilder: (_, index) => timeline[index]['is_appointment'] == true
                          ? meetingCard(timeline[index]) : _messageTile(
                          timeline[index],
                          box.maxWidth.clamp(0, 500).toDouble() * .80,
                        ),
                      ),
                    ),
            ),
            if (chatLocked)
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const PassyText('Cuộc trò chuyện đã đóng'),
                subtitle: PassyText(reopenState ?? 'Đã qua 24 giờ kể từ khi hoàn tất giao dịch.'),
                trailing: reopenState == null
                    ? TextButton(onPressed: reopenBusy ? null : requestReopen,
                        child: const PassyText('Yêu cầu mở lại'))
                    : widget.preview
                        ? TextButton(onPressed: () => setState(() {
                            chatLocked = false;
                            reopenState = null;
                          }), child: const PassyText('Mô phỏng Passy duyệt'))
                        : null,
              )
            else
              _composer(),
          ],
        ),
      ),
    ),
  );
  }
}

class _ChatReactionButton extends StatefulWidget {
  const _ChatReactionButton({
    required this.reactions,
    required this.active,
    required this.onChoose,
    required this.onPicker,
    required this.options,
  });

  final Map<String, int> reactions;
  final bool active;
  final ValueChanged<String> onChoose;
  final VoidCallback onPicker;
  final Map<String, String> options;

  @override
  State<_ChatReactionButton> createState() => _ChatReactionButtonState();
}

class _ChatReactionButtonState extends State<_ChatReactionButton> {
  final portal = OverlayPortalController();
  Timer? leave;

  void _show() {
    leave?.cancel();
    portal.show();
  }

  void _scheduleHide() {
    leave?.cancel();
    leave = Timer(const Duration(milliseconds: 180), portal.hide);
  }

  @override
  void dispose() {
    leave?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: portal,
    overlayChildBuilder: (context, info) {
      final origin = info.childPaintTransform.getTranslation();
      final width = (widget.options.length * 36.0 + 8).clamp(
        0.0,
        (info.overlaySize.width - 8).clamp(0.0, double.infinity),
      );
      final left = (origin.x + info.childSize.width - width).clamp(
        4.0,
        (info.overlaySize.width - width - 4).clamp(4.0, double.infinity),
      );
      return Stack(
        children: [
          Positioned(
            left: left,
            top: origin.y < 52
                ? origin.y + info.childSize.height
                : origin.y - 40,
            width: width,
            height: 40,
            child: MouseRegion(
              onEnter: (_) => leave?.cancel(),
              onExit: (_) => _scheduleHide(),
              child: Material(
                color: Colors.white,
                elevation: 4,
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      for (final option in widget.options.entries)
                        Expanded(
                          child: IconButton(
                            tooltip: option.value,
                            padding: EdgeInsets.zero,
                            icon: Text(
                              option.key,
                              style: const TextStyle(fontSize: 19),
                            ),
                            onPressed: () {
                              portal.hide();
                              widget.onChoose(option.key);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    child: MouseRegion(
      onEnter: (_) => _show(),
      onExit: (_) => _scheduleHide(),
      child: Semantics(
        button: true,
        label: 'Thả tim',
        selected: widget.active,
        child: Material(
          color: Colors.white,
          shape: const StadiumBorder(side: BorderSide(color: line)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () {
              portal.hide();
              widget.onChoose('❤️');
            },
            onLongPress: () {
              portal.hide();
              widget.onPicker();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: widget.reactions.isEmpty
                  ? const Icon(Icons.favorite_border, size: 13, color: muted)
                  : Text(
                      widget.reactions.entries
                          .map(
                            (entry) =>
                                '${entry.key}${entry.value > 1 ? ' ${entry.value}' : ''}',
                          )
                          .join(' '),
                      style: const TextStyle(fontSize: 11),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
}
