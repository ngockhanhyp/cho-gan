part of 'passy_donation.dart';

const _donationPaper = Color(0xFFF8F2E8);
const _donationGreen = Color(0xFF264538);
const _donationPolicy = 1;
const _donationStatuses = {
  'submitted': 'Đã gửi đăng ký',
  'approved': 'Đã duyệt · Chờ Passy nhận đồ',
  'dispatched': 'Đã gửi đi tình nguyện',
  'received': 'Passy đã nhận · Chờ đợt phù hợp',
  'delivered': 'Đã chuyển đến nơi tiếp nhận',
  'declined': 'Không tiếp nhận',
  'returned': 'Đã trả lại hiện vật',
  'cancelled': 'Đã hủy',
};
const _donationTransitions = {
  'submitted': ['approved', 'declined'],
  'approved': ['received', 'declined'],
  'received': ['dispatched', 'returned'],
  'dispatched': ['dispatched', 'delivered', 'returned'],
};
const _donationSteps = [
  (
    'Gửi thông tin hiện vật',
    'Đăng ký bất cứ lúc nào. Ghi rõ số lượng, tình trạng và cách Passy có thể liên hệ.',
  ),
  (
    'Chờ Passy xác nhận',
    'Sau khi duyệt, Passy gửi hướng dẫn để bạn bàn giao hiện vật. Đội tiếp nhận và giữ đồ đến đợt phù hợp.',
  ),
  (
    'Theo dõi món đồ',
    'Khi đồ thực sự được gửi đi, Passy cập nhật nơi nhận, ngày gửi, ngày đến dự kiến và xác nhận khi đã bàn giao.',
  ),
];
const _donationRules = [
  (
    'Gửi đồ phù hợp với nhu cầu',
    'Chọn đồ sạch, còn dùng tốt và thuộc quyền của bạn. Ghi rõ số lượng và mọi khuyết điểm. Mỗi đợt công bố riêng các nhóm đồ tiếp nhận.',
  ),
  (
    'Chờ xác nhận trước khi mang đồ đến',
    'Passy có thể từ chối món không phù hợp với nhu cầu hoặc không đủ điều kiện sử dụng. Bạn chờ hướng dẫn bàn giao sau khi được duyệt. Bạn có thể hủy trước khi Passy ghi nhận đã nhận đồ.',
  ),
  (
    'Theo dõi đến lúc bàn giao',
    'Passy theo dõi hiện vật đến điểm tiếp nhận đã công bố. Nếu không thể bàn giao, Passy liên hệ để thống nhất cách trả lại. Hiện vật được dùng cho mục đích của đợt quyên góp.',
  ),
  (
    'Bảo vệ thông tin liên hệ',
    'Passy dùng thông tin liên hệ để xử lý đăng ký và hẹn bàn giao. Chỉ bạn và người phụ trách của Passy xem được đăng ký.',
  ),
];

typedef _DonationRow = Map<String, dynamic>;

class DonationPage extends StatefulWidget {
  const DonationPage({
    super.key,
    this.preview = false,
    this.manage = false,
    this.registerOnOpen = false,
    this.embedded = false,
  });
  final bool preview;
  final bool manage;
  final bool embedded;
  final bool registerOnOpen;

  @override
  State<DonationPage> createState() => _DonationPageState();
}

class _DonationPageState extends State<DonationPage> {
  static const _example = <String, dynamic>{
    'id': 'preview',
    'title': 'Đồ dùng cho một góc học tập',
    'recipient': 'Điểm tiếp nhận minh họa',
    'purpose': 'Gom đồ dùng học tập còn tốt để chuyển đến nơi đang cần.',
    'accepted_items': 'Ba lô sạch, hộp bút, sách thiếu nhi còn nguyên vẹn.',
    'handover': 'Passy sẽ hẹn địa điểm nhận đồ sau khi duyệt.',
    'is_open': true,
  };

  final _previewCampaigns = <_DonationRow>[
    {..._example},
  ];
  final _previewRequests = <_DonationRow>[];
  final _previewEvents = <_DonationRow>[];
  late final StreamSubscription<AuthState>? _auth;
  late Future<(List<_DonationRow>, List<_DonationRow>)> _data;
  bool _previewManage = false;
  bool _openedRegistration = false;
  bool _busy = false;
  String? _requestFilter;
  final _campaignAnchor = GlobalKey();

  bool get _manage => widget.preview ? _previewManage : widget.manage;

  @override
  void initState() {
    super.initState();
    _data = _load();
    _auth = widget.preview
        ? null
        : db.auth.onAuthStateChange.listen((event) {
            if (mounted &&
                (event.event == AuthChangeEvent.signedIn ||
                    event.event == AuthChangeEvent.signedOut)) {
              _reload();
            }
          });
  }

  @override
  void dispose() {
    _auth?.cancel();
    super.dispose();
  }

  Future<(List<_DonationRow>, List<_DonationRow>)> _load() async {
    if (widget.preview) {
      return (
        _previewCampaigns
            .where((row) => _manage || row['is_open'] == true)
            .toList(),
        List.of(_previewRequests.reversed),
      );
    }
    final uid = db.auth.currentUser?.id;
    if (_manage && (uid == null || await db.rpc('has_permission', params: {'permission': 'donations.manage'}) != true)) {
      throw const FormatException(
        'Tài khoản chưa được cấp quyền điều phối quyên góp.',
      );
    }
    const campaignFields =
        'id,title,recipient,purpose,accepted_items,handover,is_open';
    final campaigns =
        await (_manage
                ? db.from('donation_campaigns').select(campaignFields)
                : db
                      .from('donation_campaigns')
                      .select(campaignFields)
                      .eq('is_open', true))
            .order('created_at', ascending: false);
    final requests = uid == null
        ? <_DonationRow>[]
        : await (_manage
                  ? db
                        .from('donation_requests')
                        .select('*,donation_campaigns(title,recipient)')
                  : db
                        .from('donation_requests')
                        .select('*,donation_campaigns(title,recipient)')
                        .eq('donor_id', uid))
              .order('created_at', ascending: false);
    return (campaigns, requests);
  }

  void _reload() => setState(() {
    _requestFilter = null;
    _data = _load();
  });

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _requestFilter = null;
          _data = _load();
        });
      }
    }
  }

  Future<void> _register([_DonationRow? campaign]) async {
    if (!widget.preview && db.auth.currentUser == null) {
      await _donationLogin(context);
      if (!mounted || db.auth.currentUser == null) return;
    }
    final fields = await _donationForm(
      context,
      title: 'Đăng ký hiện vật',
      summary: campaign == null
          ? 'Passy xét duyệt rồi hướng dẫn bàn giao hiện vật. Khi đồ thực sự được gửi đi, bạn sẽ thấy lộ trình trong đăng ký.'
          : '${campaign['title']}\n${campaign['accepted_items']}',
      acceptRules: true,
      fields: const [
        ('Hiện vật, số lượng và tình trạng', 5, 1000),
        ('Email hoặc số điện thoại để Passy liên hệ', 5, 160),
      ],
    );
    if (!mounted || fields == null) return;
    await _change(() async {
      if (widget.preview) {
        final id = 'preview-${_previewRequests.length + 1}';
        _previewRequests.add({
          'id': id,
          'items': fields[0],
          'contact': fields[1],
          'status': 'submitted',
          'donation_campaigns': campaign,
        });
        _recordPreview(id, 'submitted', '');
      } else {
        await db.from('donation_requests').insert({
          'campaign_id': campaign?['id'],
          'items': fields[0],
          'contact': fields[1],
          'policy_version': _donationPolicy,
        });
      }
      if (mounted) {
        notice(
          context,
          'Đã gửi đăng ký. Bạn có thể theo dõi trong mục Đóng góp của tôi.',
        );
      }
    });
  }

  void _recordPreview(
    String id,
    String status,
    String note, {
    String? sent,
    String? arrival,
  }) {
    _previewEvents.add({
      'request_id': id,
      'status': status,
      'note': note,
      'created_at': DateTime.now().toIso8601String(),
      'dispatch_date': status == 'dispatched' ? sent : null,
      'arrival_date': arrival,
    });
  }

  Future<List<_DonationRow>> _events(_DonationRow request) async =>
      widget.preview
      ? _previewEvents
            .where((row) => row['request_id'] == request['id'])
            .toList()
      : await db
            .from('donation_events')
            .select()
            .eq('request_id', request['id'])
            .order('id');

  Future<void> _update(
    _DonationRow request,
    String status,
    List<_DonationRow> campaigns,
  ) async {
    _DonationRow? campaign;
    String? dispatchDate;
    String? arrivalDate;
    final today = _donationToday();
    if (status == 'dispatched' && request['status'] == 'received') {
      final open = campaigns.where((row) => row['is_open'] == true).toList();
      if (open.isEmpty) {
        notice(context, 'Hãy mở một đợt có điểm tiếp nhận đã xác nhận trước.');
        return;
      }
      campaign = await showDialog<_DonationRow>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const PassyText('Chọn đợt đã gửi đi'),
          children: [
            for (final row in open)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, row),
                child: Text('${row['title']} · ${row['recipient']}'),
              ),
          ],
        ),
      );
      if (!mounted || campaign == null) return;
      final sent = await showDatePicker(
        context: context,
        helpText: 'Ngày thực tế gửi đi',
        initialDate: today,
        firstDate: DateTime(today.year - 1, today.month, today.day),
        lastDate: today,
      );
      if (!mounted || sent == null) return;
      dispatchDate = sent.toIso8601String().split('T').first;
    }
    if (status == 'dispatched' || status == 'delivered') {
      final sent = DateTime.parse(
        dispatchDate ?? request['dispatch_date'] as String,
      );
      final date = await showDatePicker(
        context: context,
        helpText: status == 'dispatched'
            ? 'Ngày dự kiến đến nơi nhận'
            : 'Ngày bàn giao thực tế',
        initialDate: today,
        firstDate: sent,
        lastDate: status == 'dispatched'
            ? DateTime(today.year + 1, today.month, today.day)
            : today,
      );
      if (!mounted || date == null) return;
      arrivalDate = date.toIso8601String().split('T').first;
    }
    final details = await _donationForm(
      context,
      title: _donationStatuses[status]!,
      summary: switch (status) {
        'cancelled' => 'Bạn muốn hủy đăng ký hiện vật này?',
        'dispatched' => 'Ghi lộ trình có thể chia sẻ, gồm điểm gửi, điểm đến và chặng trung chuyển nếu có.',
        'approved' => 'Cho người góp biết món nào được duyệt, giờ và địa điểm bàn giao cho Passy.',
        _ => 'Ghi cập nhật cho người đóng góp. Khi đã chuyển, ghi nơi nhận và ngày bàn giao.',
      },
      fields: status == 'cancelled'
          ? const []
          : const [('Cập nhật cho người đóng góp', 5, 500)],
    );
    if (!mounted || details == null) return;
    final changes = <String, dynamic>{
      'status': status,
      'note': details.firstOrNull ?? '',
      if (campaign != null) 'campaign_id': campaign['id'],
      if (dispatchDate != null) 'dispatch_date': dispatchDate,
      if (arrivalDate != null) 'arrival_date': arrivalDate,
    };
    await _change(() async {
      if (widget.preview) {
        request.addAll(changes);
        if (campaign != null) request['donation_campaigns'] = campaign;
        _recordPreview(
          request['id'] as String,
          status,
          changes['note'] as String,
          sent: request['dispatch_date'] as String?,
          arrival: arrivalDate,
        );
      } else {
        final changed = await db
            .from('donation_requests')
            .update(changes)
            .eq('id', request['id'])
            .eq('status', request['status'])
            .eq('note', request['note'] as String)
            .select('id')
            .maybeSingle();
        if (changed == null && mounted) {
          notice(context, 'Trạng thái đã thay đổi. Danh sách sẽ được tải lại.');
        }
      }
    });
  }

  DateTime _donationToday() {
    final vnNow = DateTime.now().toUtc().add(const Duration(hours: 7));
    return DateTime(vnNow.year, vnNow.month, vnNow.day);
  }

  Future<void> _newCampaign() async {
    final details = await _donationForm(
      context,
      title: 'Tạo đợt tiếp nhận',
      summary: 'Đợt được lưu ở trạng thái đóng. Chỉ mở sau khi Passy xác nhận nhu cầu và cách bàn giao với nơi tiếp nhận.',
      fields: const [
        ('Tên đợt', 3, 120),
        ('Đơn vị hoặc điểm tiếp nhận đã xác nhận', 3, 160),
        ('Nhu cầu và mục tiêu của đợt', 10, 1000),
        ('Hiện vật tiếp nhận', 3, 500),
        ('Cách bàn giao', 3, 500),
      ],
    );
    if (!mounted || details == null) return;
    final row = {
      'title': details[0],
      'recipient': details[1],
      'purpose': details[2],
      'accepted_items': details[3],
      'handover': details[4],
    };
    await _change(() async {
      if (widget.preview) {
        _previewCampaigns.add({
          'id': 'campaign-${_previewCampaigns.length}',
          'is_open': false,
          ...row,
        });
      } else {
        await db.from('donation_campaigns').insert(row);
      }
    });
  }

  Future<void> _toggleCampaign(_DonationRow row) async {
    if (row['is_open'] != true) {
      final confirmed = await _donationForm(
        context,
        title: 'Mở tiếp nhận',
        summary:
            'Xác nhận ${row['recipient']} đã đồng ý tiếp nhận đúng nhóm hiện vật và cách bàn giao được công bố.',
        fields: const [],
      );
      if (!mounted || confirmed == null) return;
    }
    await _change(() async {
      final open = row['is_open'] != true;
      if (widget.preview) {
        row['is_open'] = open;
      } else {
        await db
            .from('donation_campaigns')
            .update({'is_open': open})
            .eq('id', row['id'])
            .select('id')
            .single();
      }
    });
  }

  Widget _hero(bool ready) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: ColoredBox(
      color: _donationPaper,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 710;
          final copy = Padding(
            padding: EdgeInsets.all(wide ? 40 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const PassyText(
                  'QUYÊN GÓP CÙNG PASSY',
                  style: TextStyle(
                    color: _donationGreen,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 14),
                PassyText(
                  'Cho món đồ một\nhành trình mới',
                  style: TextStyle(
                    color: _donationGreen,
                    fontFamily: 'Georgia',
                    fontSize: wide ? 51 : 35,
                    height: 1.07,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                const PassyText(
                  'Một chiếc ba lô bạn đã cất lâu có thể trở lại đường đến lớp. Gửi những món đồ cũ còn dùng tốt để Passy kết nối với nơi đang cần.',
                  style: TextStyle(
                    color: _donationGreen,
                    fontSize: 16,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _donationGreen,
                    foregroundColor: Colors.white,
                  ),
                  icon: Icon(
                    ready
                        ? Icons.volunteer_activism_outlined
                        : Icons.arrow_downward,
                  ),
                  label: PassyText(
                    ready ? 'Đăng ký hiện vật' : 'Xem đợt tiếp nhận',
                  ),
                  onPressed: ready
                      ? (_busy ? null : () => _register())
                      : () {
                          final target = _campaignAnchor.currentContext;
                          if (target != null) {
                            Scrollable.ensureVisible(
                              target,
                              duration: const Duration(milliseconds: 300),
                            );
                          }
                        },
                ),
              ],
            ),
          );
          final image = Image.asset(
            'assets/brand/donation-handover.jpg',
            width: double.infinity,
            height: wide ? double.infinity : 205,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          );
          return wide
              ? Stack(
                  children: [
                    Row(
                      children: [
                        Expanded(child: copy),
                        const Spacer(),
                      ],
                    ),
                    Positioned.fill(left: box.maxWidth / 2, child: image),
                  ],
                )
              : Column(children: [image, copy]);
        },
      ),
    ),
  );

  Widget _campaign(_DonationRow row) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${row['title']}',
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            '${row['recipient']}',
            style: const TextStyle(
              color: _donationGreen,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text('${row['purpose']}'),

          const SizedBox(height: 10),
          const PassyText(
            'Hiện vật tiếp nhận',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          Text('${row['accepted_items']}'),
          const SizedBox(height: 8),
          const PassyText(
            'Bàn giao',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          Text('${row['handover']}'),
          const SizedBox(height: 16),
          if (_manage)
            OutlinedButton(
              onPressed: _busy ? null : () => _toggleCampaign(row),
              child: PassyText(
                row['is_open'] == true ? 'Đóng tiếp nhận' : 'Mở tiếp nhận',
              ),
            )
          else
            FilledButton(
              onPressed: _busy ? null : () => _register(row),
              child: const PassyText('Góp cho đợt này'),
            ),
        ],
      ),
    ),
  );

  Future<void> _openRequest(
    _DonationRow row,
    List<_DonationRow> campaigns,
  ) async {
    final id = row['status'] as String;
    final status = await showDialog<String>(
      context: context,
      builder: (context) => _DonationRequestDetails(
        request: row,
        events: _events(row),
        actions: _manage
            ? _donationTransitions[id] ?? const <String>[]
            : const ['submitted', 'approved'].contains(id)
            ? const ['cancelled']
            : const [],
      ),
    );
    if (mounted && status != null) await _update(row, status, campaigns);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: widget.embedded ? null : AppBar(
      title: PassyText(_manage ? 'Điều phối quyên góp' : 'Quyên góp'),
      actions: [
        if (!widget.preview && !_manage)
          IconButton(
            tooltip: tr('Sao chép liên kết quyên góp'),
            icon: const Icon(Icons.link),
            onPressed: () async {
              final url = passySiteBase.resolve(
                '${passyBasePath(passySiteBase)}quyen-gop/',
              );
              await Clipboard.setData(ClipboardData(text: url.toString()));
              if (context.mounted) {
                notice(context, 'Đã sao chép liên kết quyên góp.');
              }
            },
          ),
        if (widget.preview)
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    setState(() {
                      _previewManage = !_previewManage;
                      _requestFilter = null;
                    });
                    _reload();
                  },
            child: PassyText(_manage ? 'Vai người đóng góp' : 'Vai điều phối'),
          ),
      ],
    ),
    body: FutureBuilder(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final missingSchema = switch (snapshot.error) {
          PostgrestException(code: 'PGRST205' || '42P01' || '42703') => true,
          _ => false,
        };
        final ready =
            snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError;
        if (widget.registerOnOpen &&
            !_openedRegistration &&
            ready &&
            !_manage) {
          _openedRegistration = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_register());
          });
        }
        return PageBody(
          maxWidth: 1010,
          children: [
            if (widget.preview)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.science_outlined),
                  title: PassyText('Bản xem thử với dữ liệu minh họa'),
                  subtitle: PassyText(
                    'Bạn có thể thử cả hai vai. Dữ liệu chỉ tồn tại trong màn này.',
                  ),
                ),
              ),
            if (!_manage) ...[
              _hero(ready),
              const SizedBox(height: 24),
              const SectionTitle('Từ nhà bạn đến nơi đang cần'),
              _DonationSteps(),
              const SizedBox(height: 16),
              _DonationPolicyPanel(),
              const SizedBox(height: 16),
              const SizedBox(height: 24),
            ] else
              const _DonationPartnerReferences(),
            KeyedSubtree(
              key: _campaignAnchor,
              child: SectionTitle(
                _manage ? 'Quản lý đợt' : 'Đợt đang tiếp nhận',
                trailing: _manage && ready
                    ? TextButton(
                        onPressed: _busy ? null : _newCampaign,
                        child: const PassyText('Tạo đợt'),
                      )
                    : null,
              ),
            ),
            if (!ready) ...[
              if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator()
              else
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: PassyText(
                    snapshot.error is FormatException
                        ? (snapshot.error as FormatException).message
                        : missingSchema
                        ? 'Chương trình đang chuẩn bị mở tiếp nhận.'
                        : 'Chưa tải được chương trình quyên góp.',
                  ),
                  trailing: missingSchema
                      ? (kIsWeb && Uri.base.path.startsWith('/test/')
                            ? TextButton(
                                onPressed: () => Navigator.pushNamed(
                                  context,
                                  widget.registerOnOpen
                                      ? '/donation-register-preview'
                                      : '/donation-preview',
                                ),
                                child: const PassyText('Thử quy trình'),
                              )
                            : null)
                      : TextButton(
                          onPressed: _reload,
                          child: const PassyText('Tải lại'),
                        ),
                ),
            ] else if (data != null) ...[
              if (data.$1.isEmpty)
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: PassyText('Chưa có đợt tiếp nhận'),
                  subtitle: PassyText(
                    'Passy sẽ công bố nhu cầu, nơi tiếp nhận và cách bàn giao khi có đợt mới.',
                  ),
                ),
              for (final row in data.$1) _campaign(row),
              const SizedBox(height: 24),
              if (_manage || widget.preview || db.auth.currentUser != null) ...[
                SectionTitle(
                  _manage ? 'Điều phối đăng ký' : 'Đóng góp của tôi',
                ),
                if (data.$2.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: const PassyText('Tất cả'),
                        selected: _requestFilter == null,
                        onSelected: (_) =>
                            setState(() => _requestFilter = null),
                      ),
                      for (final status in _donationStatuses.entries)
                        if (data.$2.any((row) => row['status'] == status.key))
                          ChoiceChip(
                            label: PassyText(status.value),
                            selected: _requestFilter == status.key,
                            onSelected: (_) =>
                                setState(() => _requestFilter = status.key),
                          ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                if (data.$2.every(
                  (row) =>
                      _requestFilter != null && row['status'] != _requestFilter,
                ))
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: PassyText('Chưa có đăng ký phù hợp'),
                  ),
                for (final row in data.$2.where(
                  (row) =>
                      _requestFilter == null || row['status'] == _requestFilter,
                ))
                  Card(
                    child: ListTile(
                      title: Text(
                        '${row['donation_campaigns']?['title'] ?? 'Chưa xếp đợt'}',
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${row['items']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          PassyText(_donationStatuses[row['status']]!),
                          if ((row['status'], row['dispatch_date']) case (
                            'dispatched',
                            final String date,
                          ))
                            PassyText('Ngày gửi đi · $date'),
                        ],
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _busy ? null : () => _openRequest(row, data.$1),
                    ),
                  ),
              ] else
                TextButton(
                  onPressed: () => _donationLogin(context),
                  child: const PassyText('Đăng nhập để xem đóng góp của tôi'),
                ),
            ],
          ],
        );
      },
    ),
  );
}

class _DonationPartnerReferences extends StatelessWidget {
  const _DonationPartnerReferences();

  static const _references = [
    (
      'Hội Chữ thập đỏ Việt Nam',
      'Hỏi chi hội địa phương về nhóm đồ đang cần.',
      'https://www.redcross.org.vn/hoat-dong-trong-tam/cong-tac-xa-hoi',
    ),
    (
      'Mặt trận Tổ quốc Việt Nam',
      'Đối chiếu thông báo của đợt vận động và điểm nhận hiện vật.',
      'https://mattran.org.vn/hoat-dong/ban-van-dong-cuu-tro-trung-uong-thong-bao-thoi-gian-dung-tiep-nhan-ung-ho-dong-bao-bi-thiet-hai-do-bao-mua-lu-gay-ra-68931.html',
    ),
    (
      'Blue Dragon Children’s Foundation',
      'Xem hướng dẫn quà tặng hiện vật và hỏi nhu cầu hiện tại.',
      'https://www.bluedragon.org/get-involved/gifts-in-kind/',
    ),
  ];

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: ExpansionTile(
      title: const PassyText('Nguồn chính thức để tìm nơi tiếp nhận'),
      subtitle: const PassyText(
        'Các đầu mối tham khảo đang chờ Passy liên hệ và xác nhận.',
      ),
      children: [
        for (final (name, detail, url) in _references)
          ListTile(
            title: Text(name),
            subtitle: PassyText(detail),
            trailing: const Icon(Icons.open_in_new),
            onTap: () =>
                launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          ),
      ],
    ),
  );
}

class _DonationSteps extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth >= 740 ? 3 : 1;
      return Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          for (final (index, (title, detail)) in _donationSteps.indexed)
            SizedBox(
              width: (box.maxWidth - (columns - 1) * 12) / columns,
              child: Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.all(12),
                  leading: CircleAvatar(
                    backgroundColor: _donationPaper,
                    foregroundColor: _donationGreen,
                    child: Text('${index + 1}'),
                  ),
                  title: PassyText(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: PassyText(detail),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _DonationPolicyPanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: _donationPaper,
    child: ExpansionTile(
      leading: const Icon(Icons.fact_check_outlined, color: _donationGreen),
      title: const PassyText('Nguyên tắc tiếp nhận và trách nhiệm của Passy'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        for (final (title, detail) in _donationRules)
          ListTile(title: PassyText(title), subtitle: PassyText(detail)),
      ],
    ),
  );
}

Future<List<String>?> _donationForm(
  BuildContext context, {
  required String title,
  required String summary,
  required List<(String, int, int)> fields,
  bool acceptRules = false,
}) => showDialog<List<String>>(
  context: context,
  builder: (_) => _DonationForm(
    title: title,
    summary: summary,
    fields: fields,
    acceptRules: acceptRules,
  ),
);

class _DonationForm extends StatefulWidget {
  const _DonationForm({
    required this.title,
    required this.summary,
    required this.fields,
    required this.acceptRules,
  });
  final String title;
  final String summary;
  final List<(String, int, int)> fields;
  final bool acceptRules;

  @override
  State<_DonationForm> createState() => _DonationFormState();
}

class _DonationFormState extends State<_DonationForm> {
  final _key = GlobalKey<FormState>();
  late final _controllers = List.generate(
    widget.fields.length,
    (_) => TextEditingController(),
  );
  int _step = 0;
  bool get _review => widget.acceptRules && _step == 2;
  bool _accepted = false;

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _next() {
    if (!_review && !_key.currentState!.validate()) return;
    if (widget.acceptRules && !_review) {
      setState(() => _step++);
      return;
    }
    Navigator.pop(
      context,
      _controllers.map((controller) => controller.text.trim()).toList(),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: PassyText(
      _review
          ? 'Kiểm tra đăng ký'
          : _step == 1
          ? 'Thông tin liên hệ'
          : widget.title,
    ),
    content: SizedBox(
      width: 490,
      child: Form(
        key: _key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.acceptRules) ...[
              PassyText(switch (_step) {
                0 => 'Bước 1/3 · Hiện vật',
                1 => 'Bước 2/3 · Liên hệ',
                _ => 'Bước 3/3 · Kiểm tra',
              }, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
            ],
            PassyText(widget.summary),
            const SizedBox(height: 12),
            for (final (index, (label, minimum, maximum))
                in widget.fields.indexed)
              if (_review)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: PassyText(label),
                  subtitle: Text(_controllers[index].text.trim()),
                )
              else if (!widget.acceptRules || index == _step)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextFormField(
                    controller: _controllers[index],
                    minLines: 1,
                    maxLines: maximum > 160 ? 4 : 1,
                    maxLength: maximum,
                    decoration: InputDecoration(labelText: tr(label)),
                    validator: (value) => (value?.trim().length ?? 0) < minimum
                        ? tr('Nhập thêm thông tin')
                        : null,
                  ),
                ),
            if (_review) ...[
              _DonationPolicyPanel(),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const PassyText('Tôi đồng ý với nguyên tắc tiếp nhận.'),
                value: _accepted,
                onChanged: (value) => setState(() => _accepted = value == true),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _step > 0
            ? () => setState(() {
                _step--;
                _accepted = false;
              })
            : () => Navigator.pop(context),
        child: PassyText(_review ? 'Sửa lại' : 'Quay lại'),
      ),
      FilledButton(
        onPressed: _review && !_accepted ? null : _next,
        child: PassyText(
          _review
              ? 'Gửi đăng ký'
              : widget.acceptRules
              ? (_step == 0 ? 'Tiếp tục' : 'Kiểm tra đăng ký')
              : 'Xác nhận',
        ),
      ),
    ],
  );
}

class _DonationRequestDetails extends StatelessWidget {
  const _DonationRequestDetails({
    required this.request,
    required this.events,
    required this.actions,
  });
  final _DonationRow request;
  final Future<List<_DonationRow>> events;
  final List<String> actions;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      '${request['donation_campaigns']?['title'] ?? 'Đăng ký quyên góp'}',
    ),
    content: SizedBox(
      width: 490,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (request['donation_campaigns'] case final Map campaign)
            Text('${campaign['recipient']}'),
          if (request['dispatch_date'] case final String date)
            PassyText('Ngày gửi đi · $date'),
          if (request['arrival_date'] case final String date)
            PassyText(
              request['status'] == 'delivered'
                  ? 'Ngày bàn giao thực tế · $date'
                  : 'Ngày đến dự kiến · $date',
            ),
          const SizedBox(height: 12),
          Text('${request['items']}'),
          Text('${request['contact']}'),
          const SizedBox(height: 16),
          const SectionTitle('Lịch sử tiếp nhận'),
          FutureBuilder(
            future: events,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const PassyText('Chưa tải được lịch sử tiếp nhận.');
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              return Column(
                children: [
                  for (final event in snapshot.data!)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.check_circle_outline,
                        color: _donationGreen,
                      ),
                      title: PassyText(_donationStatuses[event['status']]!),
                      subtitle: Text(
                        [
                          timeAgo(event['created_at']),
                          if (event['dispatch_date'] case final String date)
                            'Ngày gửi đi · $date',
                          if (event['arrival_date'] case final String date)
                            event['status'] == 'delivered'
                                ? 'Ngày bàn giao thực tế · $date'
                                : 'Ngày đến dự kiến · $date',
                          if (event['note'] != '') event['note'],
                        ].join('\n'),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const PassyText('Đóng'),
      ),
      for (final status in actions)
        OutlinedButton(
          onPressed: () => Navigator.pop(context, status),
          child: PassyText(
            status == 'cancelled'
                ? 'Hủy đăng ký'
                : status == 'dispatched' && request['status'] == 'dispatched'
                ? 'Cập nhật lộ trình'
                : _donationStatuses[status]!,
          ),
        ),
    ],
  );
}

Future<void> _donationLogin(BuildContext context) => Navigator.push<void>(
  context,
  MaterialPageRoute(builder: (_) => const Login()),
);
