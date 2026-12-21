part of 'cloud_app.dart';

class StaffSummary {
  const StaffSummary({
    this.owner = false,
    this.reports = false,
    this.consignments = false,
    this.passyBadge = false,
    this.permissions = const {},
    this.title,
    this.pendingReports = 0,
    this.pendingConsignments = 0,
    this.pendingChats = 0,
  });

  final bool owner, reports, consignments, passyBadge;
  final Set<String> permissions;
  final String? title;
  final int pendingReports, pendingConsignments;
  /// Cuộc trò chuyện có tin mới mà nhân sự này chưa xem (cần quyền messages.read).
  final int pendingChats;

  static const adminPermissions = {
    'listings.moderate', 'members.view', 'messages.read', 'messages.reply', 'audit.view',
    'data.export', 'data.edit', 'data.import', 'staff.manage', 'members.suspend',
    'listings.delete', 'messages.delete', 'data.delete', 'members.delete',
    'analytics.view',
  };

  bool can(String permission) => owner || permissions.contains(permission);
  bool get canAdmin => owner || permissions.any(adminPermissions.contains);
  bool get isStaff => owner || reports || consignments || passyBadge || permissions.isNotEmpty;
  int get total => pendingReports + pendingConsignments + pendingChats;
  bool get hasConsole => owner || canAdmin || reports || consignments ||
      permissions.any((p) => p != 'listings.passy_badge');

  static Future<StaffSummary> load() async {
    final result = await db.rpc('passy_staff_summary') as Map;
    String? title;
    try { title = await db.rpc('my_staff_title') as String?; } catch (error, stack) {
      reportPassyError(error, stack, 'staff_permissions:36');}
    var chats = 0;
    final permissions = {for (final p in (result['permissions'] as List? ?? const [])) '$p'};
    if (result['owner'] == true || permissions.contains('messages.read')) {
      try {
        chats = ((await db.rpc('staff_chat_alerts') as Map)['unread'] as num?)?.toInt() ?? 0;
      } catch (error, stack) {
        reportPassyError(error, stack, 'staff_permissions:chats');
      }
    }
    return StaffSummary(
      title: title,
      owner: result['owner'] == true,
      reports: result['reports'] == true,
      consignments: result['consignments'] == true,
      passyBadge: result['passy_badge'] == true,
      permissions: permissions,
      pendingReports: (result['pending_reports'] as num?)?.toInt() ?? 0,
      pendingConsignments: (result['pending_consignments'] as num?)?.toInt() ?? 0,
      pendingChats: chats,
    );
  }
}

Widget staffCountBadge(int count, Widget child) =>
    Badge(isLabelVisible: count > 0, label: Text('$count'), child: child);

const permissionLabels = {
  'listings.moderate': 'Ẩn và sửa tin đăng',
  'listings.delete': 'Xóa tin đăng',
  'messages.delete': 'Xóa tin nhắn',
  'messages.reply': 'Trả lời hội thoại dưới tên Passy hỗ trợ',
  'data.delete': 'Xóa dữ liệu',
  'members.delete': 'Xóa tài khoản người dùng',
  'reports.handle': 'Xử lý báo cáo',
  'members.view': 'Xem thành viên',
  'messages.read': 'Đọc hội thoại (có ghi lý do)',
  'consignments.handle': 'Duyệt và xử lý ký gửi',
  'consignments.warehouses': 'Quản lý điểm tiếp nhận',
  'consignments.payout': 'Xác nhận chi trả ký gửi',
  'donations.manage': 'Điều phối quyên góp',
  'data.export': 'Xem và xuất dữ liệu',
  'data.edit': 'Sửa dữ liệu',
  'data.import': 'Nhập dữ liệu',
  'listings.passy_badge': 'Đăng tin với nhãn Passy',
  'audit.view': 'Xem nhật ký quản trị',
  'analytics.view': 'Xem báo cáo quản trị',
  'staff.manage': 'Phân quyền nhân sự',
  'members.suspend': 'Khóa và mở khóa tài khoản',
};

String staffDate(Object? iso) {
  final t = DateTime.tryParse('$iso')?.toLocal();
  return t == null ? '' : '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year}';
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
    final held = {for (final r in (current?['roles'] as List? ?? const [])) (r as Map)['role'] as String};
    final heldPermissions = {for (final r in (current?['permissions'] as List? ?? const [])) (r as Map)['permission'] as String};
    if (!context.mounted) return;
    final myPerms = {for (final x in (await db.rpc('my_permissions') as List)) '$x'};
    final amRoot = await db.rpc('is_passy_owner') == true;
    bool canGive(Iterable perms) => amRoot ||
        (!perms.any((x) => '$x' == 'staff.manage') && perms.every((x) => myPerms.contains('$x')));
    final pickedRoles = <String>{}, pickedPermissions = <String>{};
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
              const Text('Tài khoản này không thể đổi quyền tại đây.')
            else ...[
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
              for (final r in roles.where((r) => !held.contains(r['key']) && canGive(r['permissions'] as List)))
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero, dense: true, controlAffinity: ListTileControlAffinity.leading,
                  value: pickedRoles.contains(r['key']),
                  title: Text('${r['name']}'),
                  subtitle: Text('${r['description']}'),
                  onChanged: (v) => update(() {
                    v == true ? pickedRoles.add('${r['key']}') : pickedRoles.remove('${r['key']}');
                  }),
                ),
              const SizedBox(height: 8),
              const Text('Hoặc cấp riêng một quyền', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final p in permissionList.where((p) => !heldPermissions.contains(p['key']) && canGive([p['key']])))
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero, dense: true, controlAffinity: ListTileControlAffinity.leading,
                  value: pickedPermissions.contains(p['key']),
                  title: Text(permissionLabels['${p['key']}'] ?? '${p['label']}'),
                  onChanged: (v) => update(() {
                    v == true ? pickedPermissions.add('${p['key']}') : pickedPermissions.remove('${p['key']}');
                  }),
                ),
              if (pickedRoles.isNotEmpty || pickedPermissions.isNotEmpty) DropdownButtonFormField<int?>(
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
          if (pickedRoles.isNotEmpty || pickedPermissions.isNotEmpty)
            FilledButton(onPressed: () => Navigator.pop(dialog, true),
              child: Text('Cấp ${pickedRoles.length + pickedPermissions.length} mục')),
        ],
      )),
    );
    if (chosen != true || (pickedRoles.isEmpty && pickedPermissions.isEmpty) || !context.mounted) return;
    final reason = await _askReason(context, 'Lý do cấp quyền');
    if (reason == null || !context.mounted) return;
    final expires = days == null ? null : DateTime.now().add(Duration(days: days!)).toUtc().toIso8601String();
    final failed = <String>[];
    var done = 0;
    for (final r in pickedRoles) {
      try {
        await db.rpc('staff_assign_role', params: {
          'member': memberId, 'role_name': r, 'expires': expires, 'reason': reason});
        done++;
      } catch (e) { failed.add('${roles.firstWhere((x) => x['key'] == r, orElse: () => {'name': r})['name']}: ${friendly(e)}'); }
    }
    for (final k in pickedPermissions) {
      try {
        await db.rpc('staff_grant_permission', params: {
          'member': memberId, 'permission_key': k, 'expires': expires, 'reason': reason});
        done++;
      } catch (e) { failed.add('${permissionLabels[k] ?? k}: ${friendly(e)}'); }
    }
    if (context.mounted) {
      notice(context, failed.isEmpty ? 'Đã cấp $done mục cho $name.'
          : 'Đã cấp $done mục, ${failed.length} mục lỗi: ${failed.join('; ')}');
    }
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

  bool isRoot = false;
  Set<String> myPerms = {};
  List<Map> catalog = [];

  Future<List<List<Map>>> load() async {
    final members = List<Map>.from(await db.rpc('staff_members_list') as List);
    final rolesData = await db.rpc('staff_roles_list') as Map;
    final roles = List<Map>.from(rolesData['roles'] as List);
    catalog = List<Map>.from(rolesData['permissions'] as List);
    isRoot = await db.rpc('is_passy_owner') == true;
    myPerms = {for (final x in (await db.rpc('my_permissions') as List)) '$x'};
    final audit = List<Map>.from(await db.rpc('staff_audit_list', params: {'page_no': 0}) as List);
    return [members, roles, audit];
  }

  void refresh() => setState(() => data = load());

  @override
  void initState() { super.initState(); data = load(); }

  @override
  void dispose() { searchController.dispose(); super.dispose(); }

  Future<void> editRole(Map? role) async {
    final name = TextEditingController(text: '${role?['name'] ?? ''}');
    final description = TextEditingController(text: '${role?['description'] ?? ''}');
    final chosen = {for (final p in (role?['permissions'] as List? ?? const [])) '$p'};
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(role == null ? 'Tạo vai trò mới' : 'Sửa vai trò'),
        content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: name, maxLength: 60, decoration: const InputDecoration(labelText: 'Tên vai trò')),
          TextField(controller: description, maxLength: 200, decoration: const InputDecoration(labelText: 'Mô tả ngắn')),
          const SizedBox(height: 8),
          const Text('Quyền trong vai trò', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final p in catalog) CheckboxListTile(
            dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
            value: chosen.contains(p['key']),
            title: Text(permissionLabels['${p['key']}'] ?? '${p['label']}'),
            subtitle: ('${p['key']}'.endsWith('.delete'))
                ? const Text('Quyền xóa, nên chỉ cấp cho người thật sự tin cậy', style: TextStyle(fontSize: 12)) : null,
            onChanged: (v) => set(() { v == true ? chosen.add('${p['key']}') : chosen.remove('${p['key']}'); }),
          ),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
        ],
      ),
    ));
    if (ok != true || !mounted) return;
    final reason = await _askReason(context, role == null ? 'Lý do tạo vai trò' : 'Lý do sửa vai trò');
    if (reason == null || !mounted) return;
    try {
      await db.rpc('staff_role_save', params: {
        'role_key': role?['key'], 'role_name': name.text, 'role_description': description.text,
        'role_permissions': chosen.toList(), 'reason': reason,
      });
      if (mounted) { notice(context, 'Đã lưu vai trò.'); refresh(); }
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

  Future<void> deleteRole(Map role) async {
    final reason = await _askReason(context, 'Xóa vai trò ${role['name']}');
    if (reason == null || !mounted) return;
    try {
      await db.rpc('staff_role_delete', params: {'role_key': role['key'], 'reason': reason});
      if (mounted) { notice(context, 'Đã xóa vai trò.'); refresh(); }
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    }
  }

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
          bool canEdit(Map m) {
            if (m['root_owner'] == true || m['user_id'] == db.auth.currentUser?.id) return false;
            if (isRoot) return true;
            final perms = <String>{
              for (final r in (m['roles'] as List))
                for (final p in (roles.firstWhere((x) => x['key'] == (r as Map)['role'], orElse: () => {'permissions': []})['permissions'] as List)) '$p',
              for (final r in (m['permissions'] as List)) '${(r as Map)['permission']}',
            };
            return !perms.contains('staff.manage') && perms.every(myPerms.contains);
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
                title: Text('${m['name']}'),
                subtitle: Text([
                  '${m['email'] ?? ''}',
                  if (m['root_owner'] == true) 'Quản trị viên cao cấp',
                  for (final r in (m['roles'] as List))
                    '${roleName((r as Map)['role'])}${r['expires_at'] == null ? '' : ' (đến ${staffDate(r['expires_at'])})'}',
                  for (final r in (m['permissions'] as List))
                    '${roleName('perm:${(r as Map)['permission']}')}${r['expires_at'] == null ? '' : ' (đến ${staffDate(r['expires_at'])})'}',
                ].where((x) => x.isNotEmpty).join('\n')),
                isThreeLine: m['root_owner'] == true || (m['roles'] as List).isNotEmpty || (m['permissions'] as List).isNotEmpty,
                trailing: canEdit(m) ? const Icon(Icons.edit_outlined) : null,
                onTap: !canEdit(m) ? null : () async {
                  await editMemberRoles(context, m['user_id'] as String, '${m['name']}');
                  if (mounted) refresh();
                },
              ),
              if (members.isEmpty) const ListTile(title: Text('Chưa có nhân sự nào.')),
            ]),
            ListView(padding: const EdgeInsets.all(16), children: [
              if (isRoot) Align(alignment: Alignment.centerLeft, child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: FilledButton.icon(onPressed: () => editRole(null),
                  icon: const Icon(Icons.add), label: const Text('Tạo vai trò mới')),
              )),
              for (final r in roles) Card(child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${r['name']}', style: Theme.of(context).textTheme.titleMedium)),
                    Text('${r['holders'] ?? 0} người giữ', style: const TextStyle(fontSize: 12, color: muted)),
                    if (isRoot) IconButton(tooltip: 'Sửa vai trò', icon: const Icon(Icons.edit_outlined), onPressed: () => editRole(r)),
                    if (isRoot && r['is_system'] != true)
                      IconButton(tooltip: 'Xóa vai trò', icon: const Icon(Icons.delete_outline), onPressed: () => deleteRole(r)),
                  ]),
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
                  staffDate(a['created_at']),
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
