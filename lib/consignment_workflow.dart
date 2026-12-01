part of 'cloud_app.dart';

class ConsignmentWarehousesPage extends StatefulWidget {
  const ConsignmentWarehousesPage({super.key});

  @override
  State<ConsignmentWarehousesPage> createState() => _ConsignmentWarehousesPageState();
}

class _ConsignmentWarehousesPageState extends State<ConsignmentWarehousesPage> {
  late Future<List<Map<String, dynamic>>> warehouses = load();

  Future<List<Map<String, dynamic>>> load() async {
    if (await db.rpc('is_passy_owner') != true) {
      throw const AuthException('Chỉ quản trị viên cấp cao được quản lý kho.');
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
    appBar: AppBar(title: const Text('Điểm tiếp nhận ký gửi')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: warehouses,
      builder: (context, data) {
        if (data.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (data.hasError) return Center(child: Text(friendly(data.error!)));
        return PageBody(maxWidth: 680, children: [
          FilledButton.icon(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('Thêm điểm tiếp nhận'),
          ),
          const SizedBox(height: 16),
          for (final row in data.requireData)
            Card(child: ListTile(
              title: Text(row['name']),
              subtitle: Text('${row['address']}\n${row['active'] == true ? 'Đang nhận hàng' : 'Tạm ngừng nhận hàng'}'),
              isThreeLine: true,
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => edit(row),
            )),
        ]);
      },
    ),
  );
}

class _ConsignmentWarehouseForm extends StatefulWidget {
  const _ConsignmentWarehouseForm({this.row});

  final Map<String, dynamic>? row;

  @override
  State<_ConsignmentWarehouseForm> createState() => _ConsignmentWarehouseFormState();
}

class _ConsignmentWarehouseFormState extends State<_ConsignmentWarehouseForm> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.row?['name']);
  late final address = TextEditingController(text: widget.row?['address']);
  late final instructions = TextEditingController(text: widget.row?['instructions']);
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
    title: Text(widget.row == null ? 'Thêm điểm tiếp nhận' : 'Sửa điểm tiếp nhận'),
    content: Form(key: form, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(controller: name, maxLength: 100,
          decoration: const InputDecoration(labelText: 'Tên kho'),
          validator: (value) => value!.trim().length < 2 ? 'Nhập tên kho' : null),
        TextFormField(controller: address, maxLength: 240,
          decoration: const InputDecoration(labelText: 'Địa chỉ đầy đủ'),
          validator: (value) => value!.trim().length < 5 ? 'Nhập địa chỉ kho' : null),
        TextFormField(controller: instructions, maxLength: 500, maxLines: 2,
          decoration: const InputDecoration(labelText: 'Giờ nhận hàng và hướng dẫn bàn giao')),
        SwitchListTile(
          title: const Text('Đang nhận đơn mới'),
          value: active,
          onChanged: (value) => setState(() => active = value),
        ),
      ],
    ))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
      FilledButton(onPressed: () {
        if (!form.currentState!.validate()) return;
        Navigator.pop(context, {
          'name': name.text.trim(), 'address': address.text.trim(),
          'instructions': instructions.text.trim(), 'active': active,
        });
      }, child: const Text('Lưu kho')),
    ],
  );
}

class ConsignmentRequestPage extends StatefulWidget {
  const ConsignmentRequestPage({super.key, required this.row, required this.staff});

  final Map<String, dynamic> row;
  final bool staff;

  @override
  State<ConsignmentRequestPage> createState() => _ConsignmentRequestPageState();
}

class _ConsignmentRequestPageState extends State<ConsignmentRequestPage> {
  static const staffActions = {
    'pending': ['reviewing','rejected'],
    'reviewing': ['offered','rejected'],
    'offered': ['reviewing','rejected'],
    'accepted': ['received','reviewing','rejected'],
    'received': ['listed','return_pending'],
    'listed': ['sold','return_pending'],
    'sold': ['paid'],
    'return_pending': ['returned'],
  };
  static const memberActions = {
    'pending': ['cancelled'], 'reviewing': ['cancelled'],
    'offered': ['accepted','cancelled'], 'accepted': ['cancelled'],
  };
  static const actionLabels = {
    'reviewing': 'Xem xét hồ sơ', 'offered': 'Gửi đề xuất giá và phí',
    'accepted': 'Đồng ý giá và phí', 'received': 'Xác nhận kho đã nhận',
    'listed': 'Xác nhận đã đăng bán', 'sold': 'Ghi nhận đã bán',
    'paid': 'Xác nhận đã thanh toán', 'rejected': 'Từ chối tiếp nhận',
    'return_pending': 'Hẹn trả đồ', 'returned': 'Xác nhận đã trả đồ',
    'cancelled': 'Hủy yêu cầu',
  };
  late Map<String, dynamic> row = widget.row;
  late Future<List<Map<String, dynamic>>> events = readEvents();
  bool busy = false;

  Future<List<Map<String, dynamic>>> readEvents() => db.from('consignment_events')
      .select().eq('request_id', row['id']).order('id', ascending: false);

  String label(String status) => _ConsignmentPageState.statuses[status] ?? status;

  Future<void> advance(String next) async {
    final response = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ConsignmentActionForm(status: next, label: actionLabels[next]!, proposedPrice: row['agreed_sale_price'] as int? ?? row['asking_price'] as int?),
    );
    if (!mounted || response == null || busy) return;
    setState(() => busy = true);
    try {
      await db.rpc('advance_consignment', params: {
        'request_id': row['id'], 'expected_status': row['status'], 'next_status': next, ...response,
      });
      final fresh = await db.from('consignment_requests').select().eq('id', row['id']).single();
      if (mounted) setState(() { row = fresh; events = readEvents(); });
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = row['status'] as String;
    final own = row['owner_id'] == db.auth.currentUser?.id;
    final actions = {
      if (widget.staff) ...?staffActions[status],
      if (own) ...?memberActions[status],
    };
    final primary = actions.where((action) =>
        action != 'cancelled' && action != 'rejected' && action != 'return_pending').firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết yêu cầu ký gửi')),
      body: PageBody(maxWidth: 680, children: [
        Text(row['title'], style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(label(status), style: const TextStyle(color: brand, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Text(row['description']),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(row['handoff_method'] == 'passy_pickup' ? Icons.local_shipping_outlined : Icons.warehouse_outlined),
          title: Text(consignmentHandoffs[row['handoff_method']] ?? 'Điểm bàn giao'),
          subtitle: Text(row['pickup_address'] as String? ?? row['warehouse'] as String),
        ),
        if (row['pickup_lat'] is num && row['pickup_lng'] is num)
          TextButton.icon(
            onPressed: () => launchUrl(Uri.https('www.google.com', '/maps/search/', {
              'api': '1', 'query': "${row['pickup_lat']},${row['pickup_lng']}",
            }), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.map_outlined), label: const Text('Xem vị trí lấy đồ'),
          ),
        if ((widget.staff || own) && row['contact'] != null)
          SelectableText([row['contact_name'], row['contact'], row['contact_email']]
            .whereType<String>().join(' · ')),
        Wrap(spacing: 8, children: [
          for (final (index, path) in ((row['media_paths'] as List?) ?? const []).whereType<String>().indexed)
            TextButton(onPressed: () => openPassyMedia(context, 'consignment-media', path, private: true),
              child: Text(path.endsWith('.mp4') || path.endsWith('.webm') ? 'Video ${index + 1}' : 'Ảnh ${index + 1}')),
        ]),
        if (row['agreed_sale_price'] case final int price) ...[
          Text('Giá bán: ${money(price)}'),
          if (row['commission_amount'] case final int fee) ...[
            Text('Phí ký gửi: ${money(fee)}'),
            Text('Tiền về dự kiến: ${money(price - fee)}'),
          ],
        ],
        const SizedBox(height: 16),
        if (actions.isNotEmpty) const SectionTitle('Bước tiếp theo'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (primary != null)
            FilledButton(onPressed: busy ? null : () => advance(primary),
              child: Text(actionLabels[primary]!)),
          for (final action in actions.where((action) => action != primary))
            OutlinedButton(onPressed: busy ? null : () => advance(action),
              child: Text(actionLabels[action]!)),
        ]),
        const SizedBox(height: 24),
        const SectionTitle('Lịch sử xử lý'),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: events,
          builder: (context, result) {
            if (result.hasError) return Text(friendly(result.error!));
            if (!result.hasData) return const LinearProgressIndicator();
            return Column(children: [
              for (final event in result.requireData)
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(label(event['status'])),
                  subtitle: Text([timeAgo(event['created_at']), event['note']].where((v) => v != '').join('\n')),
                ),
              ListTile(leading: const Icon(Icons.send_outlined), title: const Text('Đã gửi yêu cầu'),
                subtitle: Text(timeAgo(row['created_at']))),
            ]);
          },
        ),
      ]),
    );
  }
}

class _ConsignmentActionForm extends StatefulWidget {
  const _ConsignmentActionForm({required this.status, required this.label, this.proposedPrice});
  final String status, label;
  final int? proposedPrice;

  @override
  State<_ConsignmentActionForm> createState() => _ConsignmentActionFormState();
}

class _ConsignmentActionFormState extends State<_ConsignmentActionForm> {
  final form = GlobalKey<FormState>();
  final note = TextEditingController();
  late final price = TextEditingController(text: widget.proposedPrice?.toString() ?? '');
  late final fee = TextEditingController(text: widget.proposedPrice == null
      ? '' : consignmentCommission(widget.proposedPrice!).toString());

  @override
  void dispose() {
    note.dispose();
    price.dispose();
    fee.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offer = widget.status == 'offered';
    final noteRequired = ['offered','received','paid','rejected','return_pending','returned'].contains(widget.status);
    return AlertDialog(
      title: Text(widget.label),
      content: Form(key: form, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (offer) ...[
            TextFormField(controller: price, keyboardType: TextInputType.number,
              inputFormatters: const [MarketPriceFormatter()],
              decoration: const InputDecoration(labelText: 'Giá bán đề xuất (đ)'),
              onChanged: (value) {
                final sale = parseMarketPrice(value);
                fee.text = sale == null ? '' : consignmentCommission(sale).toString();
              },
              validator: (input) => (parseMarketPrice(input ?? '') ?? 0) <= 0 ? 'Nhập giá bán' : null),
            const SizedBox(height: 8),
            TextFormField(controller: fee, keyboardType: TextInputType.number,
              inputFormatters: const [MarketPriceFormatter()],
              decoration: const InputDecoration(labelText: 'Phí ký gửi (đ)', helperText: 'Tối đa 450.000 đ mỗi sản phẩm'),
              validator: (input) {
                final amount = parseMarketPrice(input ?? '');
                if (amount != null && amount > consignmentCommissionCap) return 'Tối đa 450.000 đ mỗi sản phẩm';
                return amount == null || amount > (parseMarketPrice(price.text) ?? 0) ? 'Nhập phí hợp lệ, có thể là 0 đ' : null;
              }),
            const SizedBox(height: 8),
          ],
          TextFormField(controller: note, maxLength: 500, maxLines: 3,
            decoration: InputDecoration(labelText: 'Ghi chú ${noteRequired ? 'bắt buộc' : '(không bắt buộc)'}',
              hintText: switch (widget.status) {
                'offered' => 'Cách và thời gian bàn giao hoặc lấy đồ',
                'received' => 'Tình trạng, phụ kiện và người nhận',
                'paid' => 'Ngày thanh toán và mã đối soát nếu có',
                'return_pending' => 'Thời gian, địa điểm trả đồ',
                'returned' => 'Người nhận lại và tình trạng bàn giao',
                _ => null,
              }),
            validator: (value) => noteRequired && value!.trim().length < 3 ? 'Nhập nội dung xác nhận' : null),
        ],
      ))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Quay lại')),
        FilledButton(onPressed: () {
          if (!form.currentState!.validate()) return;
          Navigator.pop(context, {
            'customer_note': note.text.trim(),
            if (offer) 'sale_price': parseMarketPrice(price.text),
            if (offer) 'fee': parseMarketPrice(fee.text),
          });
        }, child: const Text('Xác nhận')),
      ],
    );
  }
}
