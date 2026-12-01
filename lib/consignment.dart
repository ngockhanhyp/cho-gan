part of 'cloud_app.dart';

class ConsignmentPage extends StatefulWidget {
  const ConsignmentPage({super.key, this.staffQueue = false, this.historyOnly = false});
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
    'pending': 'Chờ tiếp nhận', 'reviewing': 'Đang xem xét',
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
  bool loadingRequests = true;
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
    } catch (_) {
      if (mounted) setState(() => warehouseError = true);
    } finally {
      if (mounted) setState(() => warehouseLoading = false);
    }
  }

  Future<void> _checkMedia() async {
    try {
      await db.from('consignment_requests').select('media_paths').limit(0);
      if (mounted) setState(() => mediaEnabled = true);
    } catch (_) {}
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
        if (result.skipped) notice(context, 'Chỉ nhận ảnh JPG, PNG, WebP tối đa 5 MB hoặc video MP4, WebM tối đa 20 MB.');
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
    try {
      if (uid == null && !widget.staffQueue) return;
      final allowed = widget.staffQueue &&
          await db.rpc('has_passy_staff_permission', params: {'permission': 'consignments'}) == true;
      if (widget.staffQueue && !allowed) {
        throw const AuthException('Tài khoản chưa được cấp quyền phê duyệt ký gửi.');
      }
      final query = db.from('consignment_requests').select();
      final rows = allowed
          ? await query.order('created_at', ascending: false)
          : await query.eq('owner_id', uid!).order('created_at', ascending: false).limit(100);
      rows.sort((a, b) => (a['status'] == 'pending' || a['status'] == 'reviewing' ? 0 : 1)
          .compareTo(b['status'] == 'pending' || b['status'] == 'reviewing' ? 0 : 1));
      if (mounted && db.auth.currentUser?.id == uid) {
        setState(() { staff = allowed; requests = rows; requestError = null; });
      }
    } catch (e) {
      if (mounted) setState(() { staff = false; requests = []; requestError = friendly(e); });
    } finally {
      if (mounted) setState(() => loadingRequests = false);
    }
  }

  Future<void> _editRequest(Map<String, dynamic> row) async {
    var status = '${row['status']}';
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
        TextField(controller: commission, keyboardType: TextInputType.number, decoration:  InputDecoration(labelText: tr('Hoa hồng đã thống nhất (đ)'))),
        TextField(controller: note, maxLines: 3, decoration:  InputDecoration(labelText: tr('Ghi chú trao đổi'))),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const PassyText('Hủy')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const PassyText('Lưu'))],
    )));
    if (values == true) {
      try {
        int? amount(String s) => s.trim().isEmpty ? null : int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), ''));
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
        try { await db.storage.from('consignment-media').remove(uploaded); } catch (_) {}
      }
      if (mounted) notice(context, friendly(e));
    }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: PassyText(widget.staffQueue ? 'Phê duyệt ký gửi' : widget.historyOnly ? 'Đơn ký gửi của tôi' : 'Ký gửi tại Passy'),
      actions: [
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
        SectionTitle(staff ? 'Yêu cầu ký gửi cần xử lý' : 'Yêu cầu của tôi'),
        if (requests.isEmpty) const PassyText('Chưa có yêu cầu.'),
        ..._requestCards(),
      ],
    ]),
  );

  List<Widget> _requestCards() {
    final orders = <String, List<Map<String, dynamic>>>{};
    for (final request in requests) {
      final key = '${request['owner_id']}:${request['batch_id'] ?? request['id']}';
      (orders[key] ??= []).add(request);
    }
    return [
      for (final rows in orders.values)
        Card(child: rows.first['batch_id'] == null ? _requestTile(rows.first) : ExpansionTile(
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text('Đơn ${(rows.first['batch_id'] as String).substring(0, 8)} · ${rows.length} món'),
          subtitle: Text([
            if (staff && rows.first['contact_name'] != null) rows.first['contact_name'] as String,
            consignmentHandoffs[rows.first['handoff_method']] ?? '',
            timeAgo(rows.first['created_at']),
          ].where((part) => part.isNotEmpty).join(' · ')),
          children: [
            for (final row in rows..sort((a, b) => (a['item_number'] as int).compareTo(b['item_number'] as int)))
              _requestTile(row),
          ],
        )),
    ];
  }

  Widget _requestTile(Map<String, dynamic> r) => ListTile(
          title: Text('${r['title']} · ${tr(statuses[r['status']] ?? '${r['status']}')}'),
          subtitle: PassyText('Giá bán: ${r['asking_price'] == null ? 'Chưa nhập' : money(r['asking_price'])}'),
          onTap: workflowEnabled
              ? () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) =>
                    ConsignmentRequestPage(row: r, staff: staff)));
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
          trailing: Icon(staff ? Icons.edit_outlined : Icons.chevron_right),
        );
}
