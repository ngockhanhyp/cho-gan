part of 'passy_consignment.dart';

class ConsignmentPage extends StatefulWidget {
  const ConsignmentPage({super.key, this.staffQueue = false, this.historyOnly = false, this.embedded = false, this.adminPanel = false});
  final bool embedded;
  /// Hiển thị trong khung Quản trị: không vẽ thanh tiêu đề riêng.
  final bool adminPanel;
  final bool staffQueue;
  final bool historyOnly;
  @override
  State<ConsignmentPage> createState() => _ConsignmentPageState();
}

class _ConsignmentPageState extends State<ConsignmentPage> {
  final title = TextEditingController();
  final description = TextEditingController();
  final price = TextEditingController();
  final contact = TextEditingController();
  static const statuses = {
    'pending': 'Chờ tiếp nhận', 'reviewing': 'Đang xem xét', 'needs_info': 'Cần bổ sung',
    'offered': 'Chờ bạn xác nhận giá và phí',
    'accepted': 'Chờ bàn giao', 'received': 'Kho đã nhận đồ',
    'listed': 'Đang bán', 'sold': 'Đã bán', 'paid': 'Đã thanh toán',
    'rejected': 'Không nhận', 'return_pending': 'Chờ trả đồ',
    'returned': 'Đã trả lại', 'cancelled': 'Người gửi đã hủy',
  };
  String warehouse = 'Tòa Vinacomin, Hà Nội';
  bool workflowEnabled = false;
  bool warehouseLoading = true;
  bool warehouseError = false;
  String? warehouseId;
  List<Map<String, dynamic>> warehouses = [];
  bool staff = false;
  bool operationsEnabled = false;
  bool loadingRequests = true;
  int requestRevision = 0;
  String? requestError;
  List<Map<String, dynamic>> requests = [];
  bool busy = false;
  bool mediaEnabled = false, pickingMedia = false;
  final attachments = <PassyMediaFile>[];

  @override
  void initState() { super.initState(); _loadStaff(); _loadWarehouses(); if (!widget.staffQueue && !widget.historyOnly) _checkMedia(); }

  Future<void> _loadWarehouses() async {
    try {
      final rows = await db.from('consignment_warehouses').select()
          .eq('active', true).order('name');
      if (mounted) setState(() {
        workflowEnabled = true;
        warehouses = rows;
        warehouseId = rows.firstOrNull?['id'] as String?;
      });
    } on PostgrestException catch (e) {
      if (mounted && e.code != 'PGRST205' && e.code != '42P01') {
        setState(() => warehouseError = true);
      }
    } catch (failure, trace) { reportPassyError(failure, trace, 'consignment:59');
      if (mounted) setState(() => warehouseError = true);
    } finally {
      if (mounted) setState(() => warehouseLoading = false);
    }
  }

  Future<void> _checkMedia() async {
    try {
      await db.from('consignment_requests').select('media_paths').limit(0);
      if (mounted) setState(() => mediaEnabled = true);
    } catch (error, stack) {
      reportPassyError(error, stack, 'consignment:70');}
  }

  Future<void> _selectMedia({bool camera = false}) async {
    if (busy || pickingMedia || attachments.length >= 6) return;
    setState(() => pickingMedia = true);
    try {
      if (camera) {
        final file = await capturePassyMedia();
        if (mounted && file != null) setState(() => attachments.add(file));
      } else {
        final result = await pickMixedPassyMedia(limit: 6 - attachments.length);
        if (!mounted) return;
        setState(() => attachments.addAll(result.files));
        if (result.notice != null) notice(context, result.notice!);
      }
    } on FormatException catch (e) {
      if (mounted) notice(context, e.message);
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => pickingMedia = false);
    }
  }

  Widget mediaLinks(Map<String, dynamic> row) => Wrap(children: [
    for (final (index, path) in ((row['media_paths'] as List?) ?? const []).whereType<String>().indexed)
      TextButton(onPressed: () => openPassyMedia(context, 'consignment-media', path, private: true),
        child: Text(path.endsWith('.mp4') || path.endsWith('.webm') ? 'Video ${index + 1}' : 'Ảnh ${index + 1}')),
  ]);

  Future<void> _loadStaff() async {
    final uid = db.auth.currentUser?.id;
    final revision = ++requestRevision;
    bool isCurrent() => mounted && revision == requestRevision && db.auth.currentUser?.id == uid;
    if (!loadingRequests) setState(() => loadingRequests = true);
    try {
      if (uid == null && !widget.staffQueue) return;
      final allowed = widget.staffQueue &&
          await db.rpc('has_passy_staff_permission', params: {'permission': 'consignments'}) == true;
      if (widget.staffQueue && !allowed) {
        throw const AuthException('Tài khoản chưa được cấp quyền phê duyệt ký gửi.');
      }
      bool enabled;
      try {
        await db.from('consignment_operations').select('request_id').limit(1);
        enabled = true;
      } on PostgrestException catch (e) {
        if (!['42P01','PGRST205'].contains(e.code)) rethrow;
        enabled = false;
      }
      final canPayout = enabled && allowed && await db.rpc('has_permission', params: {'permission': 'consignments.payout'}) == true;
      final query = db.from('consignment_requests').select(enabled ? '*,consignment_operations(*)' : '*');
      final scoped = allowed ? query : query.eq('owner_id', uid!);
      final ordered = scoped.order('created_at', ascending: false).order('id');
      final rows = <Map<String, dynamic>>[];
      const pageSize = 250;
      for (var offset = 0; ; offset += pageSize) {
        final page = await ordered.range(offset, offset + pageSize - 1);
        if (!isCurrent()) return;
        rows.addAll(page.map((row) => {...row, '_can_payout': canPayout}));
        if (page.length < pageSize) break;
      }
      if (isCurrent()) {
        setState(() {
          if (staff != allowed) requestFilter = 'Tất cả';
          staff = allowed;
          operationsEnabled = enabled;
          requests = rows;
          requestError = null;
        });
      }
    } catch (e) {
      if (isCurrent()) setState(() { staff = false; requests = []; requestError = friendly(e); });
    } finally {
      if (isCurrent()) setState(() => loadingRequests = false);
    }
  }

  Future<void> _editRequest(Map<String, dynamic> row) async {
    var status = '${row['status']}';
    String? commissionError;
    int? amount(String s) => s.trim().isEmpty ? null : int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), ''));
    final sale = TextEditingController(text: '${row['agreed_sale_price'] ?? ''}');
    final commission = TextEditingController(text: '${row['commission_amount'] ?? ''}');
    final note = TextEditingController(text: '${row['staff_note'] ?? ''}');
    final values = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, refresh) => AlertDialog(
      title: PassyText('Cập nhật: ${row['title']}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${row['description']}'),
        mediaLinks(row),
        SelectableText(tr('Liên hệ: ${row['contact'] ?? tr('Chưa cung cấp')}')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(value: status, decoration:  InputDecoration(labelText: tr('Trạng thái')), items: statuses.entries.map((entry) => DropdownMenuItem(value: entry.key, child: PassyText(entry.value))).toList(), onChanged: (v) { if (v != null) refresh(() => status = v); }),
        TextField(controller: sale, keyboardType: TextInputType.number, decoration:  InputDecoration(labelText: tr('Giá bán đã thống nhất (đ)'))),
        TextField(
          controller: commission,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('Hoa hồng đã thống nhất (đ)'), errorText: commissionError),
          onChanged: (_) {
            if (commissionError != null) refresh(() => commissionError = null);
          },
        ),
        TextField(controller: note, maxLines: 3, decoration:  InputDecoration(labelText: tr('Ghi chú trao đổi'))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const PassyText('Hủy')),
        FilledButton(onPressed: () {
          final fee = amount(commission.text);
          if (fee != null && fee > consignmentCommissionCap && fee != row['commission_amount']) {
            refresh(() => commissionError = 'Tối đa 450.000 đ mỗi sản phẩm');
            return;
          }
          Navigator.pop(c, true);
        }, child: const PassyText('Lưu')),
      ],
    )));
    if (values == true) {
      try {
        await db.from('consignment_requests').update({'status': status, 'agreed_sale_price': amount(sale.text), 'commission_amount': amount(commission.text), 'staff_note': note.text.trim().isEmpty ? null : note.text.trim()}).eq('id', row['id']);
        await _loadStaff();
      } catch (e) { if (mounted) notice(context, friendly(e)); }
    }
    sale.dispose(); commission.dispose(); note.dispose();
  }

  @override
  void dispose() {
    title.dispose(); description.dispose(); price.dispose(); contact.dispose(); super.dispose();
  }

  Future<void> submit() async {
    if (db.auth.currentUser == null) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const Login()));
      if (db.auth.currentUser == null || !mounted) return;
    }
    if (title.text.trim().length < 3 || description.text.trim().length < 10) {
      notice(context, 'Nhập tên món đồ và mô tả ít nhất 10 ký tự.'); return;
    }
    if (contact.text.trim().length < 5) {
      notice(context, 'Nhập số điện thoại hoặc email để Passy liên hệ.');
      return;
    }
    if (busy || pickingMedia || warehouseLoading || warehouseError || (workflowEnabled && warehouseId == null)) return;
    final suggestedPrice = int.tryParse(price.text.replaceAll(RegExp(r'[^0-9]'), ''));
    setState(() => busy = true);
    final uploaded = <String>[];
    try {
      for (final file in attachments) {
        uploaded.add(await uploadPassyMedia('consignment-media', file));
      }
      await db.from('consignment_requests').insert({
        'owner_id': db.auth.currentUser!.id,
        'title': title.text.trim(), 'description': description.text.trim(),
        'asking_price': suggestedPrice,
        'warehouse': workflowEnabled
            ? warehouses.firstWhere((row) => row['id'] == warehouseId)['address']
            : warehouse,
        if (workflowEnabled) 'warehouse_id': warehouseId,
        'contact': contact.text.trim(),
        if (uploaded.isNotEmpty) 'media_paths': uploaded,
      });
      uploaded.clear();
      if (mounted) {
        attachments.clear();
        notice(context, 'Đã gửi yêu cầu. Passy sẽ trao đổi giá và hoa hồng trước khi nhận đồ.');
        title.clear(); description.clear(); price.clear(); contact.clear();
        await _loadStaff();
        if (mounted) await offerPassyNotifications(context,
          'Bật thông báo để biết khi Passy duyệt hoặc cập nhật yêu cầu ký gửi của bạn.');
      }
    } catch (e) {
      if (uploaded.isNotEmpty) {
        try { await db.storage.from('consignment-media').remove(uploaded); } catch (error, stack) {
          reportPassyError(error, stack, 'consignment:243');}
      }
      if (mounted) notice(context, friendly(e));
    }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionTitle('Đơn ký gửi của tôi', trailing: TextButton(
          onPressed: () => Navigator.pushNamed(context, '/consignment'),
          child: const Text('Gửi đồ'),
        )),
        if (loadingRequests) const LinearProgressIndicator(),
        if (requestError case final error?) TextButton(onPressed: _loadStaff, child: Text(error)),
        if (!loadingRequests && requestError == null) ..._requestCards(),
      ]);
    }
    return Scaffold(
    appBar: widget.adminPanel ? null : AppBar(
      title: PassyText(widget.staffQueue ? 'Phê duyệt ký gửi' : widget.historyOnly ? 'Đơn ký gửi của tôi' : 'Ký gửi tại Passy'),
      actions: [
        if (widget.historyOnly)
          TextButton.icon(
            onPressed: () => Navigator.pushNamed(context, '/consignment'),
            icon: const Icon(Icons.add), label: const Text('Gửi đồ'),
          ),
        if (widget.staffQueue || widget.historyOnly)
          IconButton(tooltip: 'Tải lại yêu cầu', onPressed: _loadStaff, icon: const Icon(Icons.refresh)),
      ],
    ),
    body: PageBody(maxWidth: 720, children: [
      if (!widget.staffQueue && !widget.historyOnly) ...[
      PassyChapterPanel(chapter: passyChapters[1], compact: true),
      const SizedBox(height: 16),
      const Wrap(spacing: 8, runSpacing: 8, children: [
        Chip(label: PassyText('Gửi thông tin món đồ')),
        Chip(label: PassyText('Thống nhất giá và hoa hồng')),
        Chip(label: PassyText('Hẹn bàn giao tại điểm nhận')),
      ]),
      const SizedBox(height: 20),
      TextField(controller: title, maxLength: 160, decoration:  InputDecoration(labelText: tr('Tên món đồ'), hintText: tr('Ví dụ: Ghế ăn gỗ còn tốt'))),
      const SizedBox(height: 12),
      TextField(controller: description, maxLength: 3000, minLines: 3, maxLines: 5, decoration:  InputDecoration(labelText: tr('Mô tả tình trạng'), hintText: tr('Tuổi sử dụng, lỗi, phụ kiện đi kèm…'))),
      const SizedBox(height: 12),
      TextField(controller: price, keyboardType: TextInputType.number, decoration:  InputDecoration(labelText: tr('Giá mong muốn (không bắt buộc)'), suffixText: tr('đ'))),
      const SizedBox(height: 12),
      if (warehouseLoading) const LinearProgressIndicator()
      else if (warehouseError)
        TextButton(onPressed: () {
          setState(() { warehouseError = false; warehouseLoading = true; });
          _loadWarehouses();
        }, child: const Text('Không tải được điểm tiếp nhận · Thử lại'))
      else if (workflowEnabled) ...[
        if (warehouses.isEmpty) const Text('Chưa có điểm tiếp nhận đang mở.')
        else DropdownButtonFormField<String>(
          value: warehouseId, isExpanded: true,
          decoration: const InputDecoration(labelText: 'Điểm tiếp nhận dự kiến'),
          items: [for (final point in warehouses)
            DropdownMenuItem(value: point['id'] as String,
              child: Text('${point['name']} · ${point['address']}', overflow: TextOverflow.ellipsis))],
          onChanged: busy ? null : (id) => setState(() => warehouseId = id),
        ),
        for (final point in warehouses)
          if (point['id'] == warehouseId && (point['instructions'] as String).isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(point['instructions'])),
      ] else
      DropdownButtonFormField<String>(value: warehouse, decoration:  InputDecoration(labelText: tr('Điểm tiếp nhận dự kiến')), items: const [DropdownMenuItem(value: 'Tòa Vinacomin, Hà Nội', child: PassyText('Tòa Vinacomin, Hà Nội')), DropdownMenuItem(value: '530 Nguyễn Trãi, Bắc Ninh', child: PassyText('530 Nguyễn Trãi, Bắc Ninh'))], onChanged: (v) { if (v != null) setState(() => warehouse = v); }),
      const SizedBox(height: 12),
      TextField(controller: contact, maxLength: 160, decoration:  InputDecoration(
        labelText: tr('Số điện thoại hoặc email liên hệ'),
        helperText: tr('Chỉ bạn và quản trị Passy xem được.'),
      )),
      const SizedBox(height: 12),
      const PassyText('Chưa phát sinh bàn giao khi gửi biểu mẫu. Phí hoa hồng, giá bán và cách nhận lại đồ sẽ được xác nhận trước khi Passy nhận món đồ.', style: TextStyle(color: muted, height: 1.5)),
      const SizedBox(height: 20),
      if (mediaEnabled) ...[
        Wrap(spacing: 8, children: [
          TextButton(onPressed: busy || pickingMedia ? null : () => _selectMedia(), child: const Text('Thêm ảnh / video')),
          TextButton(onPressed: busy || pickingMedia ? null : () => _selectMedia(camera: true), child: const Text('Chụp ảnh trong Passy')),
        ]),
        Wrap(spacing: 8, children: [
          for (final (index, file) in attachments.indexed)
            InputChip(label: Text(file.mime.startsWith('video/') ? 'Video ${index + 1}' : 'Ảnh ${index + 1}'),
              onDeleted: busy || pickingMedia ? null : () => setState(() => attachments.removeAt(index))),
        ]),
      ],
      FilledButton.icon(onPressed: busy || warehouseLoading || warehouseError || (workflowEnabled && warehouseId == null) ? null : submit, icon: const Icon(Icons.send_outlined), label: PassyText(busy ? 'Đang gửi…' : 'Gửi yêu cầu ký gửi')),
      ],
      if ((widget.staffQueue || widget.historyOnly) && loadingRequests) const LinearProgressIndicator(),
      if ((widget.staffQueue || widget.historyOnly) && requestError != null) PassyText(requestError!),
      if (staff || requests.isNotEmpty || (widget.historyOnly && !loadingRequests && requestError == null)) ...[
        const SizedBox(height: 30),
        SectionTitle(staff ? 'Quản lý ký gửi' : 'Theo dõi đơn ký gửi'),
        if (requests.isEmpty && !staff && !widget.historyOnly) const PassyText('Chưa có yêu cầu.'),
        ..._requestCards(),
      ],
    ]),
  );
  }

  static const _completed = {'paid', 'rejected', 'returned', 'cancelled'};
  static const _staffStages = <String, Set<String>>{
    'Tiếp nhận': {'pending', 'reviewing'},
    'Cần bổ sung': {'needs_info', 'offered'},
    'Giao nhận': {'accepted', 'return_pending'},
    'Chờ đăng bán': {'received'},
    'Đang bán': {'listed'},
    'Đối soát': {'sold'},
    'Đã kết thúc': _completed,
  };
  static const _sellerStages = <String, Set<String>>{
    'Cần phản hồi': {'needs_info', 'offered'},
    'Đang xử lý': {'pending', 'reviewing', 'accepted', 'received', 'listed', 'sold', 'return_pending'},
    'Đã kết thúc': _completed,
  };
  String requestFilter = 'Tất cả';
  String requestSearch = '';

  List<Widget> _requestCards() {
    final orders = <String, List<Map<String, dynamic>>>{};
    for (final request in requests) {
      final key = '${request['owner_id']}:${request['batch_id'] ?? request['id']}';
      (orders[key] ??= []).add(request);
    }
    final stages = staff ? _staffStages : _sellerStages;
    final activeStages = stages[requestFilter];
    final query = requestSearch.trim().toLowerCase();
    final visible = orders.values.where((rows) {
      final hasStage = activeStages == null || (activeStages == _completed
        ? rows.every((row) => _completed.contains(row['status']))
        : rows.any((row) => activeStages.contains(row['status'])));
      return hasStage && (query.isEmpty || rows.any((row) => [
        row['batch_id'] ?? row['id'], row['title'],
        if (staff) ...[row['contact_name'], row['contact']],
      ].any((value) => value is String && value.toLowerCase().contains(query))));
    }).toList();
    if (staff && requestFilter == 'Tất cả') {
      final priority = ['pending', 'reviewing', 'accepted', 'return_pending', 'sold', 'offered', 'received', 'listed'];
      int rank(List<Map<String, dynamic>> rows) => rows.map((r) {
        final position = priority.indexOf(r['status'] as String);
        return position < 0 ? priority.length : position;
      }).reduce((a, b) => a < b ? a : b);
      visible.sort((a, b) => rank(a).compareTo(rank(b)));
    }
    final paid = requests.where((r) => r['status'] == 'paid');
    final paidAmount = paid.fold<int>(0, (total, row) => total + _paidAmount(row));
    String amount(int value) => value == 0 ? '0 đ' : money(value);

    return [
      if (staff || widget.historyOnly) ...[
        if (staff)
          const PassyText('Theo dõi tiếp nhận, bàn giao, bán hàng và đối soát theo từng món.')
        else
          Card(
            color: brandSoft,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                const Icon(Icons.account_balance_wallet_outlined, color: brand),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Tiền đã thanh toán'),
                  Text(amount(paidAmount), style: Theme.of(context).textTheme.headlineSmall),
                ])),
                Text('${orders.length} đơn'),
              ]),
            ),
          ),
        const SizedBox(height: 14),
        TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: staff ? 'Tìm mã đơn, món đồ, tên hoặc điện thoại' : 'Tìm mã đơn hoặc tên món',
          ),
          onChanged: (value) => setState(() => requestSearch = value),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 7, runSpacing: 4, children: [
          for (final name in ['Tất cả', ...stages.keys])
            ChoiceChip(label: Text(name), selected: requestFilter == name,
              onSelected: (_) => setState(() => requestFilter = name)),
        ]),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          const PassyText('Chưa có đơn phù hợp.', style: TextStyle(color: muted)),
      ],
      for (final rows in visible)
        if (staff)
          for (final row in rows.where((row) => activeStages == null || activeStages.contains(row['status'])))
            Card(child: _requestTile(row))
        else
          _orderCard(rows),
    ];
  }

  int _paidAmount(Map<String, dynamic> row) =>
      (row['consignment_operations'] as Map?)?['paid_amount'] as int? ??
      ((row['agreed_sale_price'] as int? ?? 0) - (row['commission_amount'] as int? ?? 0));

  Widget _orderCard(List<Map<String, dynamic>> rows) {
    final first = rows.first;
    if (first['batch_id'] == null) return Card(child: _requestTile(first));
    final statusCounts = <String, int>{};
    for (final row in rows) {
      final status = row['status'] as String;
      statusCounts.update(status, (count) => count + 1, ifAbsent: () => 1);
    }
    final statusesLine = statusCounts.entries.map((entry) =>
      '${entry.value} ${(statuses[entry.key] ?? entry.key).toLowerCase()}').join(' · ');
    final method = consignmentHandoffs[first['handoff_method']];
    final paidRows = rows.where((row) => row['status'] == 'paid');
    final paidAmount = paidRows.fold<int>(0, (total, row) =>
      total + _paidAmount(row));
    final batch = first['batch_id'] as String;
    return Card(child: ExpansionTile(
      key: PageStorageKey('${first['owner_id']}:$batch'),
      leading: _ConsignmentThumbnail(
        path: rows.map(_consignmentThumbnailPath).whereType<String>().firstOrNull,
      ),
      title: Text('Đơn ${batch.substring(0, 8).toUpperCase()} · ${rows.length} món'),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(statusesLine, style: const TextStyle(color: muted)),
        Text([
          if (staff && first['contact_name'] is String) first['contact_name'] as String,
          if (method != null) method,
          timeAgo(first['created_at']),
        ].where((part) => part.isNotEmpty).join(' · ')),
        if (paidRows.isNotEmpty) Text('Đã thanh toán ${paidAmount == 0 ? '0 đ' : money(paidAmount)}'),
      ]),
      children: [
        if (staff && method != null)
          ListTile(dense: true, leading: const Icon(Icons.local_shipping_outlined),
            title: Text(first['pickup_address'] as String? ?? first['warehouse'] as String? ?? ''),
            subtitle: Text(method)),
        for (final row in rows..sort((a, b) => (a['item_number'] as int).compareTo(b['item_number'] as int)))
          _requestTile(row),
      ],
    ));
  }

  Widget _requestTile(Map<String, dynamic> r) => ListTile(
          leading: _ConsignmentThumbnail(path: _consignmentThumbnailPath(r)),
          title: Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PassyText('Giá bán: ${r['agreed_sale_price'] == null && r['asking_price'] == null ? 'Chưa nhập' : money(r['agreed_sale_price'] ?? r['asking_price'])}'),
            Text(statuses[r['status']] ?? '${r['status']}', style: const TextStyle(color: brand, fontWeight: FontWeight.w700)),
            if (r['staff_note'] case final String note when note.isNotEmpty)
              Text(note, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
          onTap: workflowEnabled
              ? () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) =>
                    ConsignmentRequestPage(row: r, staff: staff, operationsEnabled: operationsEnabled)));
                  if (mounted) await _loadStaff();
                }
              : staff ? () => _editRequest(r) : () => showDialog<void>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: Text(r['title'] ?? ''),
              content: Column(mainAxisSize: MainAxisSize.min, children: [Text([
                statuses[r['status']] ?? '',
                if (r['agreed_sale_price'] != null) 'Giá bán: ${r['agreed_sale_price']} đ',
                if (r['commission_amount'] != null) 'Hoa hồng: ${r['commission_amount']} đ',
                if (r['staff_note'] != null) r['staff_note'],
              ].join('\n')), mediaLinks(r)]),
              actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const PassyText('Đóng'))],
            ),
          ),
          trailing: const Icon(Icons.chevron_right),
        );
}


String? _consignmentThumbnailPath(Map<String, dynamic> item) =>
    ((item['media_paths'] as List?) ?? const []).whereType<String>().where(
      (path) => RegExp(r'\.(jpg|jpeg|png|webp)$', caseSensitive: false).hasMatch(path),
    ).firstOrNull;

class _ConsignmentThumbnail extends StatefulWidget {
  const _ConsignmentThumbnail({required this.path});

  final String? path;

  @override
  State<_ConsignmentThumbnail> createState() => _ConsignmentThumbnailState();
}

class _ConsignmentThumbnailState extends State<_ConsignmentThumbnail> {
  late Future<String>? imageUrl = _signImage();

  Future<String>? _signImage() {
    final path = widget.path;
    return path == null ? null : db.storage.from('consignment-media').createSignedUrl(path, 120);
  }

  @override
  void didUpdateWidget(covariant _ConsignmentThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) imageUrl = _signImage();
  }

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(
      color: soft,
      child: Center(child: Icon(Icons.inventory_2_outlined, color: muted, size: 22)),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox.square(
          dimension: 46,
          child: FutureBuilder<String>(
            future: imageUrl,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done ||
                  !snapshot.hasData) return placeholder;
              return Image.network(snapshot.requireData, fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder);
            },
          ),
        ),
      ),
    );
  }
}
