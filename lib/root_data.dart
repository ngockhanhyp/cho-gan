part of 'passy_admin.dart';

/// Dữ liệu gốc: chỉ chủ sàn. Xem, thêm, sửa, xóa mọi bảng của ứng dụng.
/// Mọi thay đổi bắt buộc ghi lý do, lưu trước/sau; dòng bị xóa vào thùng rác và khôi phục được.
class RootDataPage extends StatefulWidget {
  const RootDataPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<RootDataPage> createState() => _RootDataPageState();
}

class _RootDataPageState extends State<RootDataPage> {
  String? table;
  String search = '';
  int page = 0;
  late Future<List<Map>> tables;
  Future<Map>? rows;

  Future<List<Map>> loadTables() async =>
      List<Map>.from(await db.rpc('root_data_tables') as List);
  Future<Map> loadRows() async => await db.rpc('root_data_rows',
      params: {'p_table': table, 'p_page': page, 'p_search': search}) as Map;

  @override
  void initState() { super.initState(); tables = loadTables(); }

  void pick(String t) => setState(() { table = t; page = 0; search = ''; rows = loadRows(); });
  void reload() => setState(() { tables = loadTables(); if (table != null) rows = loadRows(); });

  Future<String?> askReason(String title, {String? warning, bool typeConfirm = false}) async {
    final reason = TextEditingController();
    final confirm = TextEditingController();
    return showDialog<String>(context: context, builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (warning != null) Container(
            padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(10)),
            child: Text(warning, style: const TextStyle(fontSize: 13)),
          ),
          TextField(controller: reason, autofocus: true, onChanged: (_) => set(() {}),
            decoration: const InputDecoration(labelText: 'Lý do (bắt buộc, được ghi vào nhật ký)')),
          if (typeConfirm) TextField(controller: confirm, onChanged: (_) => set(() {}),
            decoration: const InputDecoration(labelText: 'Gõ XÓA để xác nhận')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          FilledButton(
            onPressed: reason.text.trim().isEmpty || (typeConfirm && confirm.text.trim().toUpperCase() != 'XÓA')
                ? null : () => Navigator.pop(c, reason.text.trim()),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    ));
  }

  dynamic parse(String type, String text) {
    final t = text.trim();
    if (type == 'boolean') return t == 'true';
    if (t.isEmpty) return type == 'text' || type.startsWith('character') ? text : null;
    if (type.contains('int')) return int.tryParse(t) ?? (throw 'Giá trị "$t" không phải số nguyên');
    if (type == 'numeric' || type == 'double precision' || type == 'real') {
      return num.tryParse(t) ?? (throw 'Giá trị "$t" không phải số');
    }
    if (type == 'json' || type == 'jsonb' || type == 'ARRAY') {
      try { return jsonDecode(t); } catch (failure, trace) { reportPassyError(failure, trace, 'root_data:68'); throw 'Giá trị "$t" không phải JSON hợp lệ'; }
    }
    return t;
  }

  String show(dynamic v) => v == null ? '' : v is Map || v is List ? jsonEncode(v) : '$v';

  Future<void> edit(Map data, Map? row) async {
    final cols = List<Map>.from(data['columns'] as List);
    final pk = List<String>.from(data['pk'] as List);
    final ctrls = {for (final c in cols) '${c['name']}': TextEditingController(text: row == null ? '' : show(row['${c['name']}']))};
    final bools = {for (final c in cols) if (c['type'] == 'boolean') '${c['name']}': row?['${c['name']}'] == true};
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(row == null ? 'Thêm dòng vào $table' : 'Sửa dòng trong $table'),
        content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final col in cols) Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: col['type'] == 'boolean'
              ? SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('${col['name']}'),
                  value: bools['${col['name']}']!, onChanged: (v) => set(() => bools['${col['name']}'] = v))
              : TextField(
                  controller: ctrls['${col['name']}'],
                  readOnly: row != null && pk.contains(col['name']),
                  minLines: 1, maxLines: col['type'] == 'text' || col['type'] == 'jsonb' ? 4 : 1,
                  decoration: InputDecoration(
                    labelText: '${col['name']} · ${col['type']}${col['nullable'] == true ? '' : ' · bắt buộc'}',
                    helperText: row != null && pk.contains(col['name']) ? 'Khóa chính, không đổi được'
                        : col['generated'] == true ? 'Để trống để hệ thống tự tạo' : null,
                  ),
                ),
          ),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Tiếp tục')),
        ],
      ),
    ));
    if (ok != true) return;
    try {
      final values = <String, dynamic>{};
      for (final col in cols) {
        final name = '${col['name']}', type = '${col['type']}';
        if (row != null && pk.contains(name)) continue;
        final before = row?[name];
        final text = ctrls[name]!.text;
        final dynamic value = type == 'boolean' ? bools[name] : parse(type, text);
        if (row == null) {
          if (type == 'boolean') { if (value == true) values[name] = value; }
          else if (value != null && !(value is String && value.isEmpty)) { values[name] = value; }
        } else if (type == 'boolean' ? value != (before == true) : show(value) != show(before)) {
          values[name] = value;
        }
      }
      if (values.isEmpty) { if (mounted) notice(context, 'Chưa có gì thay đổi.'); return; }
      if (!mounted) return;
      final reason = await askReason(row == null ? 'Thêm dòng mới' : 'Lưu thay đổi',
        warning: row == null ? null : 'Sẽ đổi: ${values.keys.join(', ')}. Giá trị cũ được lưu trong nhật ký.');
      if (reason == null) return;
      await db.rpc('root_data_save', params: {
        'p_table': table,
        'p_pk': row == null ? <String, dynamic>{} : {for (final k in pk) k: row[k]},
        'p_values': values, 'p_reason': reason,
      });
      if (mounted) { notice(context, 'Đã lưu.'); reload(); }
    } catch (e) {
      if (mounted) notice(context, e is String ? e : friendly(e));
    }
  }

  Future<void> remove(Map data, Map row) async {
    final pk = List<String>.from(data['pk'] as List);
    final reason = await askReason('Xóa dòng khỏi $table',
      warning: 'Dòng sẽ bị xóa khỏi ứng dụng. Bản sao được giữ trong Thùng rác nên bạn có thể khôi phục. '
          'Nếu dòng đang được bảng khác dùng, hệ thống sẽ từ chối.', typeConfirm: true);
    if (reason == null) return;
    try {
      await db.rpc('root_data_delete', params: {
        'p_table': table, 'p_pk': {for (final k in pk) k: row[k]}, 'p_reason': reason});
      if (mounted) { notice(context, 'Đã chuyển vào Thùng rác.'); reload(); }
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  Widget tablePicker(List<Map> list) => Wrap(spacing: 8, runSpacing: 8, children: [
    for (final t in list) ChoiceChip(
      label: Text('${t['table']} · ${t['rows']}'),
      selected: table == t['table'],
      onSelected: (_) => pick('${t['table']}'),
    ),
  ]);

  Widget rowsView() => FutureBuilder<Map>(future: rows, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
    if (snap.hasError) return Text(friendly(snap.error!));
    final data = snap.data!;
    final list = List<Map>.from(data['rows'] as List);
    final total = (data['total'] as num).toInt();
    final cols = List<Map>.from(data['columns'] as List);
    final shown = cols.take(4).map((c) => '${c['name']}').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: TextField(
          decoration: const InputDecoration(labelText: 'Tìm trong bảng', prefixIcon: Icon(Icons.search)),
          textInputAction: TextInputAction.search,
          onSubmitted: (v) => setState(() { search = v; page = 0; rows = loadRows(); }),
        )),
        const SizedBox(width: 12),
        FilledButton.icon(onPressed: () => edit(data, null), icon: const Icon(Icons.add), label: const Text('Thêm dòng')),
      ]),
      const SizedBox(height: 8),
      Text('$total dòng · trang ${page + 1}', style: const TextStyle(color: muted)),
      for (final r in list) Card(
        margin: const EdgeInsets.only(top: 8), elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: line)),
        child: ListTile(
          title: Text(shown.map((k) => show(r[k])).where((s) => s.isNotEmpty).join(' · '),
            maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(cols.skip(4).take(3).map((c) => '${c['name']}: ${show(r[c['name']])}').join('   '),
            maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () => edit(data, r),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'Sửa', icon: const Icon(Icons.edit_outlined), onPressed: () => edit(data, r)),
            if ((data['pk'] as List).isNotEmpty)
              IconButton(tooltip: 'Xóa', icon: const Icon(Icons.delete_outline, color: Colors.redAccent), onPressed: () => remove(data, r)),
          ]),
        ),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(onPressed: page > 0 ? () => setState(() { page--; rows = loadRows(); }) : null, icon: const Icon(Icons.chevron_left)),
        Text('${page + 1}'),
        IconButton(onPressed: (page + 1) * 25 < total ? () => setState(() { page++; rows = loadRows(); }) : null, icon: const Icon(Icons.chevron_right)),
      ]),
    ]);
  });

  Widget tablesTab() => ListView(padding: const EdgeInsets.all(20), children: [
    Container(
      padding: const EdgeInsets.all(14), margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(color: brandSoft, borderRadius: BorderRadius.circular(12)),
      child: const Text('Khu vực toàn quyền của chủ sàn. Mọi thay đổi đều có xác nhận, ghi lý do, lưu giá trị trước/sau; '
          'dòng bị xóa vào Thùng rác và khôi phục được. Ô chạy lệnh SQL tự do không được mở.', style: TextStyle(fontSize: 13)),
    ),
    FutureBuilder<List<Map>>(future: tables, builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Text(friendly(snap.error!));
      return tablePicker(snap.data!);
    }),
    const SizedBox(height: 16),
    if (rows != null) rowsView() else const Text('Chọn một bảng để xem dữ liệu.', style: TextStyle(color: muted)),
  ]);

  Widget trashTab() => _RootTrash(onRestored: reload);
  Widget historyTab() => const _RootHistory();

  @override
  Widget build(BuildContext context) => DefaultTabController(length: 3, child: Scaffold(
    backgroundColor: widget.embedded ? Colors.transparent : null,
    appBar: widget.embedded ? null : AppBar(title: const Text('Dữ liệu gốc')),
    body: Column(children: [
      const TabBar(tabs: [Tab(text: 'Bảng dữ liệu'), Tab(text: 'Thùng rác'), Tab(text: 'Lịch sử thay đổi')]),
      Expanded(child: TabBarView(children: [tablesTab(), trashTab(), historyTab()])),
    ]),
  ));
}

class _RootTrash extends StatefulWidget {
  const _RootTrash({required this.onRestored});
  final VoidCallback onRestored;
  @override
  State<_RootTrash> createState() => _RootTrashState();
}

class _RootTrashState extends State<_RootTrash> {
  late Future<List<Map>> items = load();
  Future<List<Map>> load() async => List<Map>.from(await db.rpc('root_data_trash_list') as List);

  Future<void> restore(Map t) async {
    try {
      await db.rpc('root_data_restore', params: {'p_trash_id': t['id']});
      if (mounted) { notice(context, 'Đã khôi phục.'); setState(() => items = load()); widget.onRestored(); }
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map>>(future: items, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snap.hasError) return Center(child: Text(friendly(snap.error!)));
    final list = snap.data!;
    if (list.isEmpty) return const Center(child: Text('Thùng rác trống.'));
    return ListView(padding: const EdgeInsets.all(20), children: [
      for (final t in list) Card(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: line)),
        child: ListTile(
          title: Text('${t['table_name']} · ${jsonEncode(t['pk'])}'),
          subtitle: Text('Lý do: ${t['reason']}\n${t['deleted_at']}\n${jsonEncode(t['row_data'])}', maxLines: 4, overflow: TextOverflow.ellipsis),
          isThreeLine: true,
          trailing: TextButton.icon(onPressed: () => restore(t), icon: const Icon(Icons.restore), label: const Text('Khôi phục')),
        ),
      ),
    ]);
  });
}

class _RootHistory extends StatelessWidget {
  const _RootHistory();
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: db.rpc('root_data_changes_list'),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text(friendly(snap.error!)));
      final list = List<Map>.from(snap.data as List);
      if (list.isEmpty) return const Center(child: Text('Chưa có thay đổi nào.'));
      const ops = {'insert': 'Thêm', 'update': 'Sửa', 'delete': 'Xóa', 'restore': 'Khôi phục'};
      return ListView(padding: const EdgeInsets.all(20), children: [
        for (final c in list) Card(
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: line)),
          child: ListTile(
            title: Text('${ops[c['op']] ?? c['op']} · ${c['table_name']} · ${jsonEncode(c['pk'])}'),
            subtitle: Text([
              'Lý do: ${c['reason']}',
              if (c['before'] != null) 'Trước: ${jsonEncode(c['before'])}',
              if (c['after'] != null) 'Sau: ${jsonEncode(c['after'])}',
              '${c['created_at']}',
            ].join('\n'), maxLines: 6, overflow: TextOverflow.ellipsis),
            isThreeLine: true,
          ),
        ),
      ]);
    },
  );
}
