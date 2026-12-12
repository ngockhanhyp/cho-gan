part of 'cloud_app.dart';

class StaffSummary {
  const StaffSummary({
    this.owner = false,
    this.reports = false,
    this.consignments = false,
    this.passyBadge = false,
    this.permissions = const {},
    this.pendingReports = 0,
    this.pendingConsignments = 0,
  });

  final bool owner, reports, consignments, passyBadge;
  final Set<String> permissions;
  final int pendingReports, pendingConsignments;

  static const adminPermissions = {
    'listings.moderate', 'members.view', 'messages.read', 'audit.view',
    'data.export', 'data.edit', 'data.import', 'staff.manage', 'members.suspend',
  };

  bool can(String permission) => owner || permissions.contains(permission);
  bool get canAdmin => owner || permissions.any(adminPermissions.contains);
  bool get isStaff => owner || reports || consignments || passyBadge || permissions.isNotEmpty;
  int get total => pendingReports + pendingConsignments;
  bool get hasConsole => owner || canAdmin || reports || consignments ||
      permissions.any((p) => p != 'listings.passy_badge');

  static Future<StaffSummary> load() async {
    final result = await db.rpc('passy_staff_summary') as Map;
    return StaffSummary(
      owner: result['owner'] == true,
      reports: result['reports'] == true,
      consignments: result['consignments'] == true,
      passyBadge: result['passy_badge'] == true,
      permissions: {for (final p in (result['permissions'] as List? ?? const [])) '$p'},
      pendingReports: (result['pending_reports'] as num?)?.toInt() ?? 0,
      pendingConsignments: (result['pending_consignments'] as num?)?.toInt() ?? 0,
    );
  }
}

Widget staffCountBadge(int count, Widget child) =>
    Badge(isLabelVisible: count > 0, label: Text('$count'), child: child);

const permissionLabels = {
  'listings.moderate': 'Ẩn, sửa, xóa tin đăng',
  'reports.handle': 'Xử lý báo cáo',
  'members.view': 'Xem thành viên',
  'messages.read': 'Đọc hội thoại (có ghi lý do)',
  'consignments.handle': 'Duyệt và xử lý ký gửi',
  'consignments.warehouses': 'Quản lý điểm tiếp nhận',
  'consignments.payout': 'Xác nhận chi trả ký gửi',
  'donations.manage': 'Điều phối quyên góp',
  'data.export': 'Xem và xuất dữ liệu',
  'data.edit': 'Sửa và xóa dữ liệu',
  'data.import': 'Nhập dữ liệu',
  'listings.passy_badge': 'Đăng tin với nhãn Passy',
  'audit.view': 'Xem nhật ký quản trị',
  'staff.manage': 'Phân quyền nhân sự',
  'members.suspend': 'Khóa và mở khóa tài khoản',
};

String _date(Object? iso) {
  final t = DateTime.tryParse('$iso')?.toLocal();
  return t == null ? '' : '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year}';
}

String staffLevelLabel(Object? level) {
  final l = (level as num?)?.toInt() ?? 5;
  return l == 0 ? 'Cấp 0 · Chủ sàn' : l >= 5 ? 'Chưa xếp cấp' : 'Cấp $l';
}

Future<String?> _askReason(BuildContext context, String title) async {
  var input = '';
  return showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: TextField(
        maxLength: 300, autofocus: true,
        decoration: const InputDecoration(labelText: 'Lý do (ít nhất 5 ký tự)'),
        onChanged: (v) => input = v.trim(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Hủy')),
        FilledButton(onPressed: () { if (input.length >= 5) Navigator.pop(dialog, input); },
          child: const Text('Xác nhận')),
      ],
    ),
  );
}

/// Gán hoặc thu hồi vai trò của một thành viên.
Future<void> editMemberRoles(BuildContext context, String memberId, String name) async {
  try {
    final catalog = await db.rpc('staff_roles_list') as Map;
    final roles = List<Map>.from(catalog['roles'] as List);
    final permissionList = List<Map>.from(catalog['permissions'] as List);
    final members = List<Map>.from(await db.rpc('staff_members_list') as List);
    final current = members.where((m) => m['user_id'] == memberId).firstOrNull;
    final myLevel = ((await db.rpc('my_staff_level')) as num?)?.toInt() ?? 5;
    var level = (current?['level'] as num?)?.toInt() ?? 5;
    final canManage = current == null || current['can_manage'] == true;
    final held = {for (final r in (current?['roles'] as List? ?? const [])) (r as Map)['role'] as String};
    final heldPermissions = {for (final r in (current?['permissions'] as List? ?? const [])) (r as Map)['permission'] as String};
    if (!context.mounted) return;
    String? role, permission;
    int? days;
    final chosen = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: Text('Phân quyền · $name'),
        content: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (current?['root_owner'] == true)
              const Text('Tài khoản này là Chủ sàn gốc, không thể đổi quyền tại đây.')
            else if (!canManage)
              const Text('Bạn chỉ quản lý được người ở cấp thấp hơn cấp của bạn.')
            else ...[
              const Text('Cấp bậc quản trị', style: TextStyle(fontWeight: FontWeight.w700)),
              Row(children: [
                Expanded(child: DropdownButton<int>(
                  isExpanded: true, value: level,
                  items: [
                    for (final l in [for (var i = 1; i <= 5; i++) i].where((l) => l > myLevel))
                      DropdownMenuItem(value: l, child: Text(staffLevelLabel(l))),
                  ],
                  onChanged: (v) async {
                    if (v == null || v == level) return;
                    final reason = await _askReason(dialog, 'Lý do đổi cấp bậc');
                    if (reason == null) return;
                    try {
                      await db.rpc('staff_set_level', params: {
                        'member': memberId, 'new_level': v >= 5 ? null : v, 'reason': reason});
                      update(() => level = v);
                      if (context.mounted) notice(context, 'Đã đổi cấp bậc.');
                    } catch (e) {
                      if (context.mounted) notice(context, friendly(e));
                    }
                  },
                )),
              ]),
              const Text('Mỗi cấp chỉ quản lý được người ở cấp thấp hơn mình. Quyền phân quyền chỉ cấp cho cấp 1 đến 3.',
                style: TextStyle(fontSize: 12, color: muted)),
              const Divider(),
              const Text('Vai trò đang giữ', style: TextStyle(fontWeight: FontWeight.w700)),
              if (held.isEmpty) const Text('Chưa có vai trò nào.'),
              for (final r in held)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${roles.firstWhere((x) => x['key'] == r, orElse: () => {'name': r})['name']}'),
                  trailing: TextButton(
                    onPressed: () async {
                      final reason = await _askReason(dialog, 'Thu hồi vai trò');
                      if (reason == null) return;
                      try {
                        await db.rpc('staff_revoke_role', params: {'member': memberId, 'role_name': r, 'reason': reason});
                        held.remove(r);
                        update(() {});
                        if (context.mounted) notice(context, 'Đã thu hồi vai trò.');
                      } catch (e) {
                        if (context.mounted) notice(context, friendly(e));
                      }
                    },
                    child: const Text('Thu hồi'),
                  ),
                ),
              for (final p in heldPermissions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(permissionLabels[p] ?? p),
                  subtitle: const Text('Quyền cấp riêng'),
                  trailing: TextButton(
                    onPressed: () async {
                      final reason = await _askReason(dialog, 'Thu hồi quyền');
                      if (reason == null) return;
                      try {
                        await db.rpc('staff_revoke_permission', params: {'member': memberId, 'permission_key': p, 'reason': reason});
                        heldPermissions.remove(p);
                        update(() {});
                        if (context.mounted) notice(context, 'Đã thu hồi quyền.');
                      } catch (e) {
                        if (context.mounted) notice(context, friendly(e));
                      }
                    },
                    child: const Text('Thu hồi'),
                  ),
                ),
              const Divider(),
              const Text('Gán thêm vai trò (gói quyền)', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final r in roles.where((r) => !held.contains(r['key'])))
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero, dense: true,
                  value: r['key'] as String, groupValue: role,
                  title: Text('${r['name']}'),
                  subtitle: Text('${r['description']}'),
                  onChanged: (v) => update(() { role = v; permission = null; }),
                ),
              const SizedBox(height: 8),
              const Text('Hoặc cấp riêng một quyền', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final p in permissionList.where((p) => !heldPermissions.contains(p['key'])))
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero, dense: true,
                  value: p['key'] as String, groupValue: permission,
                  title: Text(permissionLabels['${p['key']}'] ?? '${p['label']}'),
                  onChanged: (v) => update(() { permission = v; role = null; }),
                ),
              if (role != null || permission != null) DropdownButtonFormField<int?>(
                initialValue: days,
                decoration: const InputDecoration(labelText: 'Thời hạn'),
                items: const [
                  DropdownMenuItem(value: null, child: Text('Không giới hạn')),
                  DropdownMenuItem(value: 7, child: Text('7 ngày')),
                  DropdownMenuItem(value: 30, child: Text('30 ngày')),
                  DropdownMenuItem(value: 90, child: Text('90 ngày')),
                ],
                onChanged: (v) => update(() => days = v),
              ),
            ],
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Đóng')),
          if (role != null || permission != null) FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Cấp quyền')),
        ],
      )),
    );
    if (chosen != true || (role == null && permission == null) || !context.mounted) return;
    final reason = await _askReason(context, 'Lý do cấp quyền');
    if (reason == null || !context.mounted) return;
    final expires = days == null ? null : DateTime.now().add(Duration(days: days!)).toUtc().toIso8601String();
    if (role != null) {
      await db.rpc('staff_assign_role', params: {
        'member': memberId, 'role_name': role, 'expires': expires, 'reason': reason});
    } else {
      await db.rpc('staff_grant_permission', params: {
        'member': memberId, 'permission_key': permission, 'expires': expires, 'reason': reason});
    }
    if (context.mounted) notice(context, 'Đã cấp quyền cho $name.');
  } catch (e) {
    if (context.mounted) notice(context, friendly(e));
  }
}

/// Trang Nhân sự: danh sách người giữ vai trò, thêm người mới, vai trò và nhật ký.
class StaffRolesPage extends StatefulWidget {
  const StaffRolesPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<StaffRolesPage> createState() => _StaffRolesPageState();
}

class _StaffRolesPageState extends State<StaffRolesPage> {
  late Future<List<List<Map>>> data;
  final searchController = TextEditingController();
  List<Map> found = [];

  Future<List<List<Map>>> load() async {
    final members = List<Map>.from(await db.rpc('staff_members_list') as List);
    final roles = List<Map>.from((await db.rpc('staff_roles_list') as Map)['roles'] as List);
    final audit = List<Map>.from(await db.rpc('staff_audit_list', params: {'page_no': 0}) as List);
    return [members, roles, audit];
  }

  void refresh() => setState(() => data = load());

  @override
  void initState() { super.initState(); data = load(); }

  @override
  void dispose() { searchController.dispose(); super.dispose(); }

  Future<void> search() async {
    try {
      final result = List<Map>.from(await db.rpc('staff_find_member', params: {'term': searchController.text}) as List);
      if (mounted) setState(() => found = result);
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: widget.embedded ? null : AppBar(
        title: const Text('Nhân sự và phân quyền'),
        bottom: const TabBar(tabs: [Tab(text: 'Nhân sự'), Tab(text: 'Vai trò'), Tab(text: 'Nhật ký')]),
        actions: [IconButton(tooltip: 'Tải lại', onPressed: refresh, icon: const Icon(Icons.refresh))],
      ),
      body: Column(children: [
        if (widget.embedded) Row(children: [
          const Expanded(child: TabBar(tabs: [Tab(text: 'Nhân sự'), Tab(text: 'Vai trò'), Tab(text: 'Nhật ký')])),
          IconButton(tooltip: 'Tải lại', onPressed: refresh, icon: const Icon(Icons.refresh)),
        ]),
        Expanded(child: FutureBuilder<List<List<Map>>>(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return Center(child: TextButton(
            onPressed: refresh, child: Text('${friendly(snapshot.error!)} · Thử lại')));
          final [members, roles, audit] = snapshot.data!;
          String roleName(Object? key) {
            final k = '$key';
            if (k.startsWith('perm:')) return permissionLabels[k.substring(5)] ?? k;
            return '${roles.firstWhere((r) => r['key'] == key, orElse: () => {'name': key})['name']}';
          }
          return TabBarView(children: [
            ListView(padding: const EdgeInsets.all(16), children: [
              TextField(
                controller: searchController,
                decoration: InputDecoration(
                  labelText: 'Thêm nhân sự: nhập email chính xác hoặc tên thành viên',
                  suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: search),
                ),
                onSubmitted: (_) => search(),
              ),
              for (final m in found) ListTile(
                title: Text('${m['name']}'), subtitle: Text('${m['email'] ?? ''}'),
                trailing: const Icon(Icons.add),
                onTap: () async {
                  await editMemberRoles(context, m['user_id'] as String, '${m['name']}');
                  if (mounted) { setState(() => found = []); refresh(); }
                },
              ),
              const Divider(height: 32),
              for (final m in members) ListTile(
                title: Text('${m['name']} · ${staffLevelLabel(m['level'])}${m['suspended'] == true ? ' · đã khóa' : ''}'),
                subtitle: Text([
                  '${m['email'] ?? ''}',
                  for (final r in (m['roles'] as List))
                    '${roleName((r as Map)['role'])}${r['expires_at'] == null ? '' : ' (đến ${_date(r['expires_at'])})'}',
                  for (final r in (m['permissions'] as List))
                    '${roleName('perm:${(r as Map)['permission']}')}${r['expires_at'] == null ? '' : ' (đến ${_date(r['expires_at'])})'}',
                ].where((x) => x.isNotEmpty).join('\n')),
                isThreeLine: (m['roles'] as List).isNotEmpty || (m['permissions'] as List).isNotEmpty,
                trailing: m['can_manage'] == true ? const Icon(Icons.edit_outlined) : null,
                onTap: m['can_manage'] != true ? null : () async {
                  await editMemberRoles(context, m['user_id'] as String, '${m['name']}');
                  if (mounted) refresh();
                },
              ),
              if (members.isEmpty) const ListTile(title: Text('Chưa có nhân sự nào.')),
            ]),
            ListView(padding: const EdgeInsets.all(16), children: [
              for (final r in roles) Card(child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r['name']}', style: Theme.of(context).textTheme.titleMedium),
                  Text('${r['description']}'),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final p in (r['permissions'] as List))
                      Chip(label: Text(permissionLabels['$p'] ?? '$p')),
                  ]),
                ]),
              )),
            ]),
            ListView(padding: const EdgeInsets.all(16), children: [
              for (final a in audit) ListTile(
                title: Text('${a['actor'] ?? '?'} → ${a['member'] ?? '?'} · ${a['action']}'),
                subtitle: Text([
                  'Trước: ${(a['before'] as List).map(roleName).join(', ').isEmpty ? '—' : (a['before'] as List).map(roleName).join(', ')}',
                  'Sau: ${(a['after'] as List).map(roleName).join(', ').isEmpty ? '—' : (a['after'] as List).map(roleName).join(', ')}',
                  if ('${a['reason']}'.isNotEmpty) 'Lý do: ${a['reason']}',
                  _date(a['created_at']),
                ].join('\n')),
                isThreeLine: true,
              ),
              if (audit.isEmpty) const ListTile(title: Text('Chưa có thay đổi quyền nào.')),
            ]),
          ]);
        },
      )),
      ]),
    ),
  );
}
