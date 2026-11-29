part of 'cloud_app.dart';

class ConsignmentPage extends StatefulWidget {
  const ConsignmentPage({super.key});
  @override
  State<ConsignmentPage> createState() => _ConsignmentPageState();
}

class _ConsignmentPageState extends State<ConsignmentPage> {
  static final intake = Uri.https('passy-kygui.netlify.app', '/').replace(fragment: 'dang-ky');
  static const statuses = {
    'pending': 'Chờ tiếp nhận', 'reviewing': 'Đang xem xét',
    'accepted': 'Đã thống nhất', 'received': 'Đã nhận đồ',
    'listed': 'Đang bán', 'sold': 'Đã bán', 'paid': 'Đã thanh toán',
    'rejected': 'Không nhận', 'returned': 'Đã trả lại',
  };
  bool staff = false;
  List<Map<String, dynamic>> requests = [];
  bool loading = false;
  String? loadError;

  @override
  void initState() { super.initState(); _loadStaff(); }

  Future<void> _loadStaff() async {
    if (db.auth.currentUser == null) return;
    setState(() { loading = true; loadError = null; });
    try {
      final allowed = await db.rpc('is_moderator') as bool;
      if (!mounted) return;
      final rows = await db.from('consignment_requests').select().order('created_at', ascending: false).limit(100);
      if (mounted) setState(() { staff = allowed; requests = rows; });
    } catch (e) {
      if (mounted) setState(() => loadError = friendly(e));
    } finally {
      if (mounted) setState(() => loading = false);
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

  Future<void> openIntake() async {
    final opened = await launchUrl(intake, mode: LaunchMode.externalApplication);
    if (!opened && mounted) notice(context, 'Chưa mở được biểu mẫu ký gửi. Vui lòng thử lại.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const PassyText('Ký gửi tại Passy')),
    body: PageBody(maxWidth: 720, children: [
      PassyChapterPanel(chapter: passyChapters[1], compact: true),
      const SizedBox(height: 16),
      const SectionTitle('Đăng ký ký gửi'),
      const PassyText('Từ 5 sản phẩm mỗi đợt. Passy cũng hỗ trợ shop và xưởng thanh lý, xả kho. Chuẩn bị ảnh rõ tình trạng sản phẩm, số điện thoại và giá mong muốn.'),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: openIntake, icon: const Icon(Icons.open_in_new),
        label: const Text('Mở biểu mẫu ký gửi')),
      const SizedBox(height: 8),
      const PassyText('Bạn có thể gửi đơn miễn phí, không cần tài khoản. Passy gọi xác nhận sản phẩm, giá, kho nhận và phương án hoàn trả trước khi bạn gửi hàng.'),
      const SizedBox(height: 24),
      const SectionTitle('Phí trên từng sản phẩm bán được'),
      const ListTile(title: Text('Dưới 60.000 đ'), trailing: Text('18.000 đ')),
      const ListTile(title: Text('60.000–130.000 đ'), trailing: Text('28.000 đ')),
      const ListTile(title: Text('Trên 130.000 đ'), trailing: Text('25% giá bán')),
      const PassyText('Hàng chưa bán được không phát sinh phí ký gửi. Passy đối soát và thanh toán trong khoảng 20–50 ngày.'),
      if (loading) const LinearProgressIndicator(),
      if (loadError != null)
        TextButton(onPressed: _loadStaff, child: const Text('Thử tải lại các yêu cầu trên Passy')),
      if (staff || requests.isNotEmpty) ...[
        const SizedBox(height: 30),
        SectionTitle(staff ? 'Yêu cầu ký gửi cần xử lý' : 'Yêu cầu đã gửi trong tài khoản'),
        if (requests.isEmpty) const PassyText('Chưa có yêu cầu.'),
        ...requests.map((r) => Card(child: ListTile(
          title: Text('${r['title']} · ${tr(statuses[r['status']] ?? '${r['status']}')}'),
          subtitle: PassyText('${r['warehouse']}\nGiá mong muốn: ${r['asking_price'] == null ? 'Chưa nhập' : money(r['asking_price'])}'),
          isThreeLine: true,
          onTap: staff ? () => _editRequest(r) : () => showDialog<void>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: Text(r['title'] ?? ''),
              content: Text([
                statuses[r['status']] ?? '',
                if (r['agreed_sale_price'] != null) 'Giá bán: ${r['agreed_sale_price']} đ',
                if (r['commission_amount'] != null) 'Hoa hồng: ${r['commission_amount']} đ',
                if (r['staff_note'] != null) r['staff_note'],
              ].join('\n')),
              actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const PassyText('Đóng'))],
            ),
          ),
          trailing: Icon(staff ? Icons.edit_outlined : Icons.chevron_right),
        ))),
      ],
    ]),
  );
}
