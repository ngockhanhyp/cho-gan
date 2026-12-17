part of 'cloud_app.dart';

class ConsignmentWarehousesPage extends StatefulWidget {
  const ConsignmentWarehousesPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<ConsignmentWarehousesPage> createState() =>
      _ConsignmentWarehousesPageState();
}

class _ConsignmentWarehousesPageState extends State<ConsignmentWarehousesPage> {
  late Future<List<Map<String, dynamic>>> warehouses = load();

  Future<List<Map<String, dynamic>>> load() async {
    if (await db.rpc('has_permission', params: {'permission': 'consignments.warehouses'}) != true) {
      throw const AuthException('Tài khoản chưa được cấp quyền quản lý điểm tiếp nhận.');
    }
    return db.from('consignment_warehouses').select().order('name');
  }

  Future<void> edit([Map<String, dynamic>? row]) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ConsignmentWarehouseForm(row: row),
    );
    if (!mounted || result == null) return;
    try {
      final table = db.from('consignment_warehouses');
      if (row == null) {
        await table.insert(result);
      } else {
        await table.update(result).eq('id', row['id']).select('id').single();
      }
      if (!mounted) return;
      setState(() => warehouses = load());
      notice(context, 'Đã lưu điểm tiếp nhận.');
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: widget.embedded ? null : AppBar(title: const Text('Điểm tiếp nhận ký gửi')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: warehouses,
      builder: (context, data) {
        if (data.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (data.hasError) return Center(child: Text(friendly(data.error!)));
        return PageBody(
          maxWidth: 680,
          children: [
            FilledButton.icon(
              onPressed: () => edit(),
              icon: const Icon(Icons.add),
              label: const Text('Thêm điểm tiếp nhận'),
            ),
            const SizedBox(height: 16),
            for (final row in data.requireData)
              Card(
                child: ListTile(
                  title: Text(row['name']),
                  subtitle: Text(
                    '${row['address']}\n${row['active'] == true ? 'Đang nhận hàng' : 'Tạm ngừng nhận hàng'}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => edit(row),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _ConsignmentWarehouseForm extends StatefulWidget {
  const _ConsignmentWarehouseForm({this.row});

  final Map<String, dynamic>? row;

  @override
  State<_ConsignmentWarehouseForm> createState() =>
      _ConsignmentWarehouseFormState();
}

class _ConsignmentWarehouseFormState extends State<_ConsignmentWarehouseForm> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.row?['name']);
  late final address = TextEditingController(text: widget.row?['address']);
  late final instructions = TextEditingController(
    text: widget.row?['instructions'],
  );
  late bool active = widget.row?['active'] != false;

  @override
  void dispose() {
    name.dispose();
    address.dispose();
    instructions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.row == null ? 'Thêm điểm tiếp nhận' : 'Sửa điểm tiếp nhận',
    ),
    content: Form(
      key: form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: name,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Tên kho'),
              validator: (value) =>
                  value!.trim().length < 2 ? 'Nhập tên kho' : null,
            ),
            TextFormField(
              controller: address,
              maxLength: 240,
              decoration: const InputDecoration(labelText: 'Địa chỉ đầy đủ'),
              validator: (value) =>
                  value!.trim().length < 5 ? 'Nhập địa chỉ kho' : null,
            ),
            TextFormField(
              controller: instructions,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Giờ nhận hàng và hướng dẫn bàn giao',
              ),
            ),
            SwitchListTile(
              title: const Text('Đang nhận đơn mới'),
              value: active,
              onChanged: (value) => setState(() => active = value),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate()) return;
          Navigator.pop(context, {
            'name': name.text.trim(),
            'address': address.text.trim(),
            'instructions': instructions.text.trim(),
            'active': active,
          });
        },
        child: const Text('Lưu kho'),
      ),
    ],
  );
}

class ConsignmentRequestPage extends StatefulWidget {
  const ConsignmentRequestPage({
    super.key,
    required this.row,
    required this.staff,
    required this.operationsEnabled,
  }) : preview = false;

  const ConsignmentRequestPage.preview({super.key})
    : staff = true,
      operationsEnabled = true,
      preview = true,
      row = const {
        'id': 'preview',
        'title': 'Đèn bàn gỗ',
        'description':
            'Đèn dùng tốt, chao vải có vết xước nhỏ. Có dây nguồn đi kèm.',
        'asking_price': 3000000,
        'status': 'pending',
        'warehouse': 'Điểm tiếp nhận Passy tại Hà Nội',
        'handoff_method': 'dropoff',
      };

  final Map<String, dynamic> row;
  final bool staff, operationsEnabled, preview;

  @override
  State<ConsignmentRequestPage> createState() => _ConsignmentRequestPageState();
}

class _ConsignmentRequestPageState extends State<ConsignmentRequestPage> {
  static const actionsByStatus = {
    'pending': ['approve', 'request_info', 'reject'],
    'reviewing': ['approve', 'request_info', 'reject'],
    'offered': ['approve', 'request_info', 'reject'],
    'needs_info': ['approve', 'reject'],
    'accepted': ['receive', 'reject'],
    'received': ['publish', 'return'],
    'listed': ['sold', 'return'],
    'return_pending': ['returned'],
  };
  static const labels = {
    'approve': 'Phê duyệt',
    'request_info': 'Yêu cầu bổ sung',
    'supplement': 'Gửi bổ sung',
    'reject': 'Từ chối',
    'receive': 'Xác nhận nhận đồ',
    'publish': 'Đăng bán trên Passy',
    'sold': 'Ghi nhận đã bán',
    'payout': 'Xác nhận đã chuyển tiền',
    'return': 'Hẹn trả đồ',
    'returned': 'Xác nhận đã trả đồ',
    'cancel': 'Hủy yêu cầu',
  };
  late Map<String, dynamic> row = Map.of(widget.row);
  final sampleEvents = <Map<String, dynamic>>[];
  late Future<List<Map<String, dynamic>>> events = readEvents();
  late Future<List<Map<String, dynamic>>> receipts = readReceipts();
  bool busy = false;
  bool sellerView = false;

  Future<List<Map<String, dynamic>>> readEvents() async => widget.preview
      ? List.of(sampleEvents)
      : await db
            .from('consignment_events')
            .select()
            .eq('request_id', row['id'])
            .order('id', ascending: false);

  Future<List<Map<String, dynamic>>> readReceipts() async {
    if (!widget.staff || !widget.operationsEnabled) return [];
    if (widget.preview) return List.of(sampleReceipts);
    final result = await db.rpc(
      'consignment_receipt_log',
      params: {'target': row['id']},
    );
    return (result as List).cast<Map<String, dynamic>>();
  }

  final sampleReceipts = <Map<String, dynamic>>[];

  String label(String status) =>
      _ConsignmentPageState.statuses[status] ?? status;
  Map<String, dynamic> get ledger =>
      row['consignment_operations'] as Map<String, dynamic>? ?? const {};
  int? get agreed => (row['agreed_sale_price'] ?? row['asking_price']) as int?;
  int? get net => ledger['sale_amount'] == null
      ? null
      : (ledger['sale_amount'] as int) -
            (ledger['commission'] as int) -
            (ledger['seller_expense'] as int);

  void applySample(String action, Map<String, dynamic> payload) {
    final next = switch (action) {
      'approve' => 'accepted',
      'request_info' => 'needs_info',
      'supplement' => 'pending',
      'receive' => 'received',
      'publish' => 'listed',
      'sold' => 'sold',
      'payout' => 'paid',
      'return' => 'return_pending',
      'returned' => 'returned',
      'reject' => 'rejected',
      _ => 'cancelled',
    };
    final note = payload['note'] as String;
    if (action == 'request_info' || action == 'reject')
      row['staff_note'] = note;
    if (action == 'supplement' && payload['amount'] != null)
      row['asking_price'] = payload['amount'];
    if (action == 'approve') {
      row['agreed_sale_price'] = agreed;
      row['commission_amount'] = _saleFee(agreed!);
    }
    if (action == 'publish')
      row.addAll({
        'title': payload['title'],
        'description': payload['description'],
      });
    if (action == 'sold') {
      final amount = payload['amount'] as int;
      row['consignment_operations'] = {
        'sale_amount': amount,
        'commission': _saleFee(amount),
        'seller_expense': payload['expense'],
      };
    }
    if (action == 'payout') ledger['paid_amount'] = net;
    if (action == 'sold' || action == 'payout')
      sampleReceipts.insert(0, {
        'kind': action == 'sold' ? 'sale' : 'payout',
        'reference': payload['reference'],
        'expense_note': action == 'sold' ? note : null,
      });
    row['status'] = next;
    sampleEvents.insert(0, {
      'status': next,
      'note': note,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> advance(String action) async {
    if (busy) return;
    final result = await showDialog<(Map<String, dynamic>, PassyMediaFile?)>(
      context: context,
      builder: (_) => _ConsignmentActionForm(
        action: action,
        label: labels[action]!,
        row: row,
        amount: action == 'payout' ? net : agreed,
        preview: widget.preview,
      ),
    );
    if (!mounted || result == null || busy) return;
    setState(() => busy = true);
    try {
      final (payload, image) = result;
      final publicPlace = payload.remove('_stagePublicPlace') as LatLng?;
      if (widget.preview) {
        setState(() {
          applySample(action, payload);
          events = readEvents();
          receipts = readReceipts();
        });
        return;
      }
      if (image != null)
        payload['image_path'] = await uploadPassyMedia('listing-images', await passyCoverPhoto(image));
      await db.rpc(
        'operate_consignment',
        params: {
          'target': row['id'],
          'expected': row['status'],
          'action': action,
          'payload': payload,
        },
      );
      final fresh = await db
          .from('consignment_requests')
          .select('*,consignment_operations(*)')
          .eq('id', row['id'])
          .single();
      final listingId = fresh['consignment_operations']?['listing_id'];
      if (mounted && publicPlace != null && listingId is String) {
        await _saveStagePlace(context, listingId, publicPlace, true);
      }
      if (mounted)
        setState(() {
          row = {...fresh, '_can_payout': row['_can_payout']};
          events = readEvents();
          receipts = readReceipts();
        });
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = row['status'] as String;
    final staff = widget.staff && !sellerView;
    final own = widget.preview || row['owner_id'] == db.auth.currentUser?.id;
    final actions = !widget.operationsEnabled
        ? <String>[]
        : [
            if (staff) ...?actionsByStatus[status],
            if (staff && status == 'sold')
              if (net == null)
                'sold'
              else if (widget.preview || row['_can_payout'] == true)
                'payout',
            if (own && !staff && status == 'needs_info') 'supplement',
            if (own &&
                !staff &&
                [
                  'pending',
                  'reviewing',
                  'needs_info',
                  'offered',
                  'accepted',
                ].contains(status))
              'cancel',
          ];
    final photos = ((row['media_paths'] as List?) ?? const [])
        .whereType<String>();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.preview ? 'Thử vận hành ký gửi' : 'Chi tiết món ký gửi',
        ),
      ),
      body: PageBody(
        maxWidth: 760,
        children: [
          if (widget.preview) ...[
            const Text('Dữ liệu mẫu · Bạn có thể thử toàn bộ quy trình.'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Xem như người ký gửi'),
              value: sellerView,
              onChanged: busy
                  ? null
                  : (value) => setState(() => sellerView = value),
            ),
            const Divider(),
          ],
          if (!widget.operationsEnabled)
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.info_outline),
              title: Text('Luồng vận hành mới đang chờ kích hoạt.'),
              subtitle: Text('Bạn vẫn xem được hồ sơ và lịch sử đã lưu.'),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ConsignmentThumbnail(path: _consignmentThumbnailPath(row)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['title'],
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    Text(
                      label(status),
                      style: const TextStyle(
                        color: brand,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (agreed case final price?)
                      Text('Giá bán: ${_consignmentMoney(price)}'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(row['description']),
          if (row['staff_note'] case final String note when note.isNotEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.notes_outlined),
              title: const Text('Ghi chú tiếp nhận'),
              subtitle: Text(note),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.local_shipping_outlined),
            title: Text(
              consignmentHandoffs[row['handoff_method']] ?? 'Điểm bàn giao',
            ),
            subtitle: Text(
              row['pickup_address'] as String? ??
                  row['warehouse'] as String? ??
                  '',
            ),
          ),
          if ((staff || own) && row['contact'] != null)
            SelectableText(
              [
                row['contact_name'],
                row['contact'],
                row['contact_email'],
              ].whereType<String>().join(' · '),
            ),
          Wrap(
            spacing: 8,
            children: [
              for (final (index, path) in photos.indexed)
                TextButton.icon(
                  onPressed: () => openPassyMedia(
                    context,
                    'consignment-media',
                    path,
                    private: true,
                  ),
                  icon: const Icon(Icons.attachment),
                  label: Text('Tệp ${index + 1}'),
                ),
            ],
          ),
          if (ledger['listing_id'] case final String id)
            TextButton.icon(
              onPressed: () => Navigator.pushNamed(context, listingRoute(id)),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Mở bài đăng trên Passy'),
            ),
          if (net case final amount?) ...[
            const SectionTitle('Đối soát'),
            Card(
              child: Column(
                children: [
                  _moneyRow('Tiền bán thực thu', ledger['sale_amount']),
                  _moneyRow('Hoa hồng Passy', ledger['commission']),
                  _moneyRow('Chi phí đã thống nhất', ledger['seller_expense']),
                  const Divider(height: 1),
                  _moneyRow(
                    status == 'paid'
                        ? 'Đã thanh toán'
                        : 'Còn phải trả người gửi',
                    amount,
                  ),
                ],
              ),
            ),
          ],
          if (staff && widget.operationsEnabled && net != null)
            FutureBuilder<List<Map<String, dynamic>>>(
              future: receipts,
              builder: (context, snapshot) {
                if (snapshot.hasError)
                  return const Text('Chưa tải được chứng từ.');
                if (!snapshot.hasData) return const LinearProgressIndicator();
                return Column(
                  children: [
                    for (final receipt in snapshot.requireData)
                      ListTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: Text(
                          receipt['kind'] == 'sale'
                              ? 'Chứng từ thu tiền'
                              : 'Chứng từ chi trả',
                        ),
                        subtitle: SelectableText(
                          [receipt['reference'], receipt['expense_note']]
                              .whereType<String>()
                              .where((value) => value.isNotEmpty)
                              .join(' · '),
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: 16),
          if (busy) const LinearProgressIndicator(),
          if (actions.isNotEmpty) ...[
            const SectionTitle('Bước tiếp theo'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, action) in actions.indexed)
                  if (index == 0 && action != 'cancel')
                    FilledButton(
                      onPressed: busy ? null : () => advance(action),
                      child: Text(labels[action]!),
                    )
                  else
                    OutlinedButton(
                      onPressed: busy ? null : () => advance(action),
                      child: Text(labels[action]!),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          const SectionTitle('Lịch sử xử lý'),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: events,
            builder: (context, result) {
              if (result.hasError) return Text(friendly(result.error!));
              if (!result.hasData) return const LinearProgressIndicator();
              return Column(
                children: [
                  for (final event in result.requireData)
                    ListTile(
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(label(event['status'])),
                      subtitle: Text(
                        [
                          timeAgo(event['created_at']),
                          event['note'],
                        ].where((v) => v != '').join('\n'),
                      ),
                    ),
                  const ListTile(
                    leading: Icon(Icons.send_outlined),
                    title: Text('Đã gửi yêu cầu'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _moneyRow(String label, int value) => ListTile(
    dense: true,
    title: Text(label),
    trailing: Text(_consignmentMoney(value)),
  );
}

String _consignmentMoney(int amount) => amount == 0 ? '0 đ' : money(amount);

int _saleFee(int amount) {
  final fee = consignmentCommission(amount);
  return fee > amount ? amount : fee;
}

class _ConsignmentActionForm extends StatefulWidget {
  const _ConsignmentActionForm({
    required this.action,
    required this.label,
    required this.row,
    required this.amount,
    required this.preview,
  });
  final String action, label;
  final Map<String, dynamic> row;
  final int? amount;
  final bool preview;

  @override
  State<_ConsignmentActionForm> createState() => _ConsignmentActionFormState();
}

class _ConsignmentActionFormState extends State<_ConsignmentActionForm> {
  final form = GlobalKey<FormState>();
  PassyMediaFile? cover;
  bool picking = false;
  String note = '', reference = '', category = 'Khác', area = '';
  LatLng? pickup;
  late String title = '${widget.row['title']}';
  late String description = '${widget.row['description']}';
  late int? amount = widget.amount;
  int? expense = 0;

  Future<void> chooseImage() async {
    setState(() => picking = true);
    try {
      final result = await pickMixedPassyMedia(limit: 1, imagesOnly: true);
      if (mounted && result.files.isNotEmpty)
        setState(() => cover = result.files.first);
      else if (mounted && result.notice != null)
        notice(context, result.notice!);
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final publish = action == 'publish';
    final sale = action == 'sold';
    final payout = action == 'payout';
    final noteRequired =
        [
          'request_info',
          'supplement',
          'reject',
          'receive',
          'return',
          'returned',
        ].contains(action) ||
        (sale && (expense ?? 0) > 0);
    final net = sale && amount != null && expense != null
        ? amount! - _saleFee(amount!) - expense!
        : null;
    return AlertDialog(
      title: Text(widget.label),
      content: Form(
        key: form,
        child: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (publish) ...[
                  TextFormField(
                    initialValue: title,
                    maxLength: 160,
                    decoration: const InputDecoration(
                      labelText: 'Tên bài đăng công khai',
                    ),
                    onChanged: (value) => title = value.trim(),
                    validator: (_) =>
                        title.length < 4 ? 'Nhập ít nhất 4 ký tự' : null,
                  ),
                  TextFormField(
                    initialValue: description,
                    maxLength: 4000,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Mô tả công khai',
                    ),
                    onChanged: (value) => description = value.trim(),
                    validator: (_) => description.length < 10
                        ? 'Nhập ít nhất 10 ký tự'
                        : null,
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Danh mục'),
                    items: [
                      for (final name in categoryIcons.keys.skip(1))
                        DropdownMenuItem(value: name, child: Text(name)),
                    ],
                    onChanged: (value) => category = value!,
                  ),
                  const SizedBox(height: 8),
                  if (!widget.preview)
                    FormField<bool>(
                      validator: (_) =>
                          pickup == null ? 'Chọn địa điểm giao dịch' : null,
                      builder: (field) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.place_outlined),
                        title: Text(
                          pickup == null
                              ? 'Chọn địa điểm giao dịch công khai'
                              : displayMarketArea(area),
                        ),
                        subtitle: field.errorText == null
                            ? (stageMap ? const Text('Chọn điểm ký gửi công khai. Ghim sẽ hiện chính xác.') : null)
                            : Text(field.errorText!),
                        onTap: () async {
                          final choice = await pickListingPlace(
                            context,
                            currentArea: area,
                            initial: pickup,
                          );
                          if (!mounted) return;
                          if (choice?.location case final place?) {
                            setState(() {
                              area = place.area;
                              pickup = place.point;
                            });
                          }
                        },
                      ),
                    ),
                  if (cover case final image?)
                    Image.memory(image.bytes, height: 90, fit: BoxFit.contain),
                  if (!widget.preview)
                    FormField<bool>(
                      validator: (_) => cover == null
                          ? 'Cần ảnh dùng cho bài đăng công khai'
                          : null,
                      builder: (field) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OutlinedButton.icon(
                            onPressed: picking ? null : chooseImage,
                            icon: const Icon(
                              Icons.add_photo_alternate_outlined,
                            ),
                            label: const Text('Chọn ảnh công khai'),
                          ),
                          if (field.errorText != null)
                            Text(
                              field.errorText!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (widget.amount case final price?)
                    Text('Giá bán: ${_consignmentMoney(price)}'),
                ],
                if (action == 'approve')
                  if (widget.amount case final price?) ...[
                    Text('Giá bán: ${_consignmentMoney(price)}'),
                    Text(
                      'Dự kiến người gửi nhận: ${_consignmentMoney(price - _saleFee(price))} trước phí giao nhận.',
                    ),
                  ],
                if (sale || payout || action == 'supplement') ...[
                  TextFormField(
                    initialValue: amount == null
                        ? ''
                        : groupMarketDigits('$amount'),
                    readOnly: payout,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [MarketPriceFormatter()],
                    decoration: InputDecoration(
                      labelText: sale
                          ? 'Tiền bán thực thu (đ)'
                          : payout
                          ? 'Số tiền đã chuyển (đ)'
                          : 'Giá bán (đ)',
                    ),
                    onChanged: (value) =>
                        setState(() => amount = parseMarketPrice(value)),
                    validator: (_) =>
                        amount == null ||
                            amount! < (payout ? 0 : 1) ||
                            amount! > 999999999999
                        ? 'Nhập số tiền hợp lệ'
                        : null,
                  ),
                  const SizedBox(height: 8),
                ],
                if (sale) ...[
                  TextFormField(
                    initialValue: '0',
                    keyboardType: TextInputType.number,
                    inputFormatters: const [MarketPriceFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Chi phí người gửi đã đồng ý (đ)',
                    ),
                    onChanged: (value) =>
                        setState(() => expense = parseMarketPrice(value)),
                    validator: (_) =>
                        net == null || net < 0 ? 'Kiểm tra lại chi phí' : null,
                  ),
                  if (net != null && net >= 0)
                    Text('Phải trả người gửi: ${_consignmentMoney(net)}'),
                  const SizedBox(height: 8),
                ],
                if (sale || payout) ...[
                  TextFormField(
                    maxLength: 120,
                    decoration: InputDecoration(
                      labelText: sale
                          ? 'Mã chứng từ thu tiền'
                          : 'Mã giao dịch chi trả',
                      helperText:
                          'Chỉ nhập mã đối soát, không nhập số tài khoản.',
                    ),
                    onChanged: (value) => reference = value.trim(),
                    validator: (_) =>
                        reference.length < 3 ? 'Nhập mã chứng từ' : null,
                  ),
                  if (payout)
                    const Text(
                      'Xác nhận sau khi đã chuyển tiền. Passy không chuyển tiền từ màn này.',
                    ),
                  const SizedBox(height: 8),
                ],
                if (!payout)
                  TextFormField(
                    maxLength: 500,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: sale
                          ? 'Ghi chú chi phí và mã chứng từ chi'
                          : noteRequired
                          ? 'Ghi chú gửi khách'
                          : 'Ghi chú (không bắt buộc)',
                    ),
                    onChanged: (value) => note = value.trim(),
                    validator: (_) => noteRequired && note.length < 3
                        ? 'Nhập nội dung xác nhận'
                        : null,
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Quay lại'),
        ),
        FilledButton(
          onPressed: picking
              ? null
              : () {
                  if (!form.currentState!.validate()) return;
                  Navigator.pop(context, (
                    <String, dynamic>{
                      'note': note,
                      if (amount != null) 'amount': amount,
                      if (sale) 'expense': expense,
                      if (sale || payout) 'reference': reference,
                      if (publish) ...{
                        'title': title,
                        'description': description,
                        'area': area,
                        'category': category,
                      },
                      if (publish && pickup != null) ...{
                        if (stageMap) '_stagePublicPlace': pickup,
                        'latitude': publicPin(pickup)['pickup_lat'],
                        'longitude': publicPin(pickup)['pickup_lng'],
                      },
                    },
                    cover,
                  ));
                },
          child: const Text('Xác nhận'),
        ),
      ],
    );
  }
}
