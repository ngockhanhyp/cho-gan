part of 'passy_admin.dart';

/// Trung tâm quản trị Passy: một khung duy nhất cho mọi công cụ vận hành.
/// Mục nào hiện ra do quyền của người đang đăng nhập quyết định.
class _AdminItem {
  const _AdminItem(this.id, this.label, this.icon, this.permission, {this.hint = ''});
  final String id, label, hint;
  final IconData icon;
  final String? permission; // null = ai vào được trung tâm đều thấy
}

class _AdminGroup {
  const _AdminGroup(this.title, this.items);
  final String title;
  final List<_AdminItem> items;
}

const _adminGroups = [
  _AdminGroup('', [
    _AdminItem('overview', 'Tổng quan', Icons.space_dashboard_outlined, null),
    _AdminItem('analytics', 'Báo cáo quản trị', Icons.insights_outlined, 'analytics.view', hint: 'Số liệu tăng trưởng để họp và ra quyết định'),
  ]),
  _AdminGroup('Vận hành', [
    _AdminItem('reports', 'Báo cáo vi phạm', Icons.flag_outlined, 'reports.handle', hint: 'Xử lý báo cáo vi phạm'),
    _AdminItem('consignments', 'Ký gửi', Icons.fact_check_outlined, 'consignments.handle', hint: 'Duyệt và theo dõi đơn ký gửi'),
    _AdminItem('donations', 'Quyên góp', Icons.volunteer_activism_outlined, 'donations.manage', hint: 'Điều phối đóng góp'),
    _AdminItem('warehouses', 'Điểm tiếp nhận', Icons.warehouse_outlined, 'consignments.warehouses', hint: 'Kho nhận đồ ký gửi'),
  ]),
  _AdminGroup('Nội dung và cộng đồng', [
    _AdminItem('listings', 'Tin đăng', Icons.inventory_2_outlined, 'listings.moderate', hint: 'Ẩn, sửa, xóa tin'),
    _AdminItem('members', 'Thành viên', Icons.people_outline, 'members.view', hint: 'Tra cứu, khóa tài khoản'),
    _AdminItem('threads', 'Hội thoại', Icons.forum_outlined, 'messages.read', hint: 'Xem và hỗ trợ các cuộc trò chuyện'),
  ]),
  _AdminGroup('Dữ liệu', [
    _AdminItem('data', 'Dữ liệu', Icons.storage_outlined, 'data.export', hint: 'Xuất và chỉnh sửa dữ liệu'),
    _AdminItem('import', 'Nhập tin hàng loạt', Icons.upload_file_outlined, 'data.import'),
  ]),
  _AdminGroup('Hệ thống', [
    _AdminItem('staff', 'Nhân sự và phân quyền', Icons.admin_panel_settings_outlined, 'staff.manage', hint: 'Vai trò, quyền, nhật ký'),
    _AdminItem('audit', 'Nhật ký hoạt động', Icons.history, 'audit.view', hint: 'Ai đã làm gì'),
    _AdminItem('rootdata', 'Dữ liệu gốc', Icons.dataset_outlined, 'root.data', hint: 'Toàn quyền xem, sửa, xóa mọi bảng'),
  ]),
];

class AdminShell extends StatefulWidget {
  const AdminShell({super.key, this.initial});
  final String? initial;
  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  StaffSummary? staff;
  String? error;
  late final route = adminRoute(widget.initial);
  late String current = route.section;
  late String? openThread = route.thread;

  @override
  void initState() { super.initState(); reload(); }

  Future<void> reload() async {
    try {
      final s = await StaffSummary.load();
      if (mounted) setState(() { staff = s; error = null; });
    } catch (e) {
      if (mounted) setState(() => error = friendly(e));
    }
  }

  bool allowed(_AdminItem i) => i.permission == null ||
      (i.permission == 'root.data' ? staff?.owner == true : (staff?.can(i.permission!) ?? false));
  List<_AdminItem> get visible => [for (final g in _adminGroups) for (final i in g.items) if (allowed(i)) i];
  _AdminItem get currentItem => visible.firstWhere((i) => i.id == current, orElse: () => _adminGroups.first.items.first);

  int badge(String id) => switch (id) {
    'reports' => staff?.pendingReports ?? 0,
    'consignments' => staff?.pendingConsignments ?? 0,
    'threads' => staff?.pendingChats ?? 0,
    _ => 0,
  };

  void open(String id, {bool closeDrawer = false}) {
    if (closeDrawer) Navigator.of(context).pop();
    setState(() { current = id; openThread = null; });
    reload();
  }

  Widget content() {
    final key = ValueKey(current);
    return switch (current) {
      'analytics' => AdminReportPage(key: key),
      'reports' => ModerationPage(key: key, embedded: true),
      'consignments' => ConsignmentPage(key: key, staffQueue: true, adminPanel: true),
      'donations' => DonationPage(key: key, manage: true, embedded: true),
      'warehouses' => ConsignmentWarehousesPage(key: key, embedded: true),
      'listings' => OwnerConsole(key: key, embedded: true, initialSection: 'Tin đăng'),
      'members' => OwnerConsole(key: key, embedded: true, initialSection: 'Thành viên'),
      'threads' => AdminChatMonitor(key: key, initialThread: openThread, onUnreadChanged: reload),
      'audit' => OwnerConsole(key: key, embedded: true, initialSection: 'Nhật ký'),
      'data' => OwnerDataPage(key: key, embedded: true),
      'import' => OwnerImportPage(key: key, embedded: true),
      'staff' => StaffRolesPage(key: key, embedded: true),
      'rootdata' => RootDataPage(key: key, embedded: true),
      _ => _AdminOverview(key: key, staff: staff!, onOpen: open),
    };
  }

  Widget nav({required bool drawer}) {
    final user = db.auth.currentUser;
    final name = '${user?.userMetadata?['full_name'] ?? user?.email ?? ''}';
    return Container(
      width: drawer ? null : 264,
      color: Colors.white,
      child: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: InkWell(
           borderRadius: BorderRadius.circular(10),
           onTap: () => Navigator.of(context).popUntil((route) => route.isFirst),
           child: Row(children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
              child: const Text('P', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Passy', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: ink)),
              Text('Trung tâm quản trị', style: TextStyle(fontSize: 12, color: muted)),
            ])),
           ]),
          ),
        ),
        const Divider(height: 1, color: line),
        Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), children: [
          for (final g in _adminGroups) ...[
            if (g.items.any(allowed)) ...[
              if (g.title.isNotEmpty) Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
                child: Text(g.title.toUpperCase(), style: const TextStyle(
                  fontSize: 11, letterSpacing: .8, fontWeight: FontWeight.w700, color: muted)),
              ),
              for (final i in g.items.where(allowed)) navTile(i, drawer),
            ],
          ],
        ])),
        const Divider(height: 1, color: line),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            CircleAvatar(radius: 16, backgroundColor: brandSoft,
              child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                style: const TextStyle(color: brand, fontWeight: FontWeight.w700))),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ink)),
              Text(staff?.title ?? (staff?.owner == true ? 'Quản trị viên cấp cao' : 'Nhân sự Passy'), style: const TextStyle(fontSize: 12, color: muted)),
            ])),
            IconButton(
              tooltip: 'Thoát quản trị',
              icon: const Icon(Icons.logout, size: 20),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ]),
        ),
      ])),
    );
  }

  Widget navTile(_AdminItem i, bool drawer) {
    final selected = i.id == current;
    final count = badge(i.id);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? brandSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => open(i.id, closeDrawer: drawer),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(i.icon, size: 20, color: selected ? brand : muted),
              const SizedBox(width: 12),
              Expanded(child: Text(i.label, style: TextStyle(
                fontSize: 14, fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? brand : ink))),
              if (count > 0) Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(10)),
                child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget chatBell() => IconButton(
    tooltip: (staff?.pendingChats ?? 0) > 0 ? '${staff!.pendingChats} cuộc trò chuyện có tin mới' : 'Tin nhắn mới',
    onPressed: () => open('threads'),
    icon: staffCountBadge(staff?.pendingChats ?? 0, const Icon(Icons.notifications_outlined)),
  );

  @override
  Widget build(BuildContext context) {
    if (db.auth.currentUser == null) {
      return const Scaffold(body: Center(child: Text('Hãy đăng nhập để vào trung tâm quản trị.')));
    }
    if (error != null) return Scaffold(body: Center(child: TextButton(
      onPressed: reload, child: Text('$error · Thử lại'))));
    if (staff == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (visible.length <= 1) return Scaffold(
      appBar: AppBar(title: const Text('Trung tâm quản trị')),
      body: const Center(child: Padding(padding: EdgeInsets.all(24),
        child: Text('Tài khoản này chưa được cấp quyền quản trị nào.', textAlign: TextAlign.center))),
    );
    final item = currentItem;
    final wide = MediaQuery.sizeOf(context).width >= 960;
    final header = Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: line))),
      child: Row(children: [
        Icon(item.icon, color: brand),
        const SizedBox(width: 12),
        Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ink)),
          if (item.hint.isNotEmpty) Text(item.hint, style: const TextStyle(fontSize: 12, color: muted)),
        ])),
        if (staff?.can('messages.read') ?? false) chatBell(),
        IconButton(tooltip: 'Tải lại số liệu', onPressed: reload, icon: const Icon(Icons.refresh)),
      ]),
    );
    if (wide) return Scaffold(
      backgroundColor: soft,
      body: Row(children: [
        nav(drawer: false),
        const VerticalDivider(width: 1, color: line),
        Expanded(child: Column(children: [header, Expanded(child: content())])),
      ]),
    );
    return Scaffold(
      backgroundColor: soft,
      appBar: AppBar(
        title: Text(item.label),
        actions: [
          if (staff?.can('messages.read') ?? false) chatBell(),
          IconButton(tooltip: 'Tải lại', onPressed: reload, icon: const Icon(Icons.refresh)),
        ],
      ),
      drawer: Drawer(child: nav(drawer: true)),
      body: content(),
    );
  }
}

class _AdminOverview extends StatefulWidget {
  const _AdminOverview({super.key, required this.staff, required this.onOpen});
  final StaffSummary staff;
  final void Function(String id) onOpen;
  @override
  State<_AdminOverview> createState() => _AdminOverviewState();
}

class _AdminOverviewState extends State<_AdminOverview> {
  late Future<Map<String, int?>> kpis;
  late Future<List<dynamic>> activity;

  Future<int?> count(String table) async {
    try { return await db.from(table).count(CountOption.exact); } catch (failure, trace) { reportPassyError(failure, trace, 'admin_shell:261'); return null; }
  }

  Future<Map<String, int?>> loadKpis() async => {
    'listings': widget.staff.can('listings.moderate') ? await count('listings') : null,
    'members': widget.staff.can('members.view') ? await count('profiles') : null,
  };

  Future<List<dynamic>> loadActivity() async {
    if (!widget.staff.can('audit.view')) return [];
    try {
      return List.from(await db.rpc('owner_console', params: {
        'section': 'Nhật ký', 'page_no': 0, 'target': null, 'reason': '', 'search_term': ''}));
    } catch (failure, trace) { reportPassyError(failure, trace, 'admin_shell:274'); return []; }
  }

  @override
  void initState() {
    super.initState();
    kpis = loadKpis();
    activity = loadActivity();
  }

  Widget card({required Widget child, VoidCallback? onTap}) => Material(
    color: Colors.white, borderRadius: BorderRadius.circular(16),
    child: InkWell(
      borderRadius: BorderRadius.circular(16), onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
        child: child,
      ),
    ),
  );

  Widget stat(String label, String value, IconData icon, {String? to, bool alert = false}) => card(
    onTap: to == null ? null : () => widget.onOpen(to),
    child: Row(children: [
      Container(
        width: 44, height: 44,
        decoration: BoxDecoration(color: alert ? brandSoft : soft, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: alert ? brand : muted),
      ),
      const SizedBox(width: 14),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: alert ? brand : ink)),
        Text(label, style: const TextStyle(fontSize: 13, color: muted)),
      ])),
      if (to != null) const Icon(Icons.chevron_right, color: muted),
    ]),
  );

  Widget section(String title, Widget child) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Padding(padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ink))),
    child,
  ]);

  Widget grid(List<Widget> children) => LayoutBuilder(builder: (context, c) {
    final cols = c.maxWidth >= 760 ? 3 : c.maxWidth >= 480 ? 2 : 1;
    final w = (c.maxWidth - (cols - 1) * 12) / cols;
    return Wrap(spacing: 12, runSpacing: 12, children: [for (final x in children) SizedBox(width: w, child: x)]);
  });

  @override
  Widget build(BuildContext context) {
    final s = widget.staff;
    final attention = <Widget>[
      if (s.can('messages.read')) stat('Hội thoại có tin mới', '${s.pendingChats}', Icons.forum_outlined, to: 'threads', alert: s.pendingChats > 0),
      if (s.can('reports.handle')) stat('Báo cáo chờ xử lý', '${s.pendingReports}', Icons.flag_outlined, to: 'reports', alert: s.pendingReports > 0),
      if (s.can('consignments.handle')) stat('Đơn ký gửi chờ duyệt', '${s.pendingConsignments}', Icons.fact_check_outlined, to: 'consignments', alert: s.pendingConsignments > 0),
    ];
    final tools = <(String, String, IconData)>[
      ('analytics', 'Báo cáo quản trị', Icons.insights_outlined),
      ('reports', 'Báo cáo vi phạm', Icons.flag_outlined),
      ('consignments', 'Ký gửi', Icons.fact_check_outlined),
      ('donations', 'Quyên góp', Icons.volunteer_activism_outlined),
      ('listings', 'Tin đăng', Icons.inventory_2_outlined),
      ('members', 'Thành viên', Icons.people_outline),
      ('data', 'Dữ liệu', Icons.storage_outlined),
      ('staff', 'Phân quyền', Icons.admin_panel_settings_outlined),
    ];
    final shell = context.findAncestorStateOfType<_AdminShellState>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFFF8A4C), brand], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Chào ${s.title ?? (s.owner ? 'Quản trị viên cấp cao' : 'Nhân sự Passy')}', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            s.total > 0 ? 'Hôm nay có ${s.total} việc đang chờ bạn xử lý.' : 'Mọi việc đã xử lý xong. Không có gì đang chờ.',
            style: const TextStyle(color: Colors.white, fontSize: 14)),
        ]),
      ),
      const SizedBox(height: 12),
      if (attention.isNotEmpty) section('Cần xử lý', grid(attention)),
      FutureBuilder<Map<String, int?>>(future: kpis, builder: (context, snap) {
        final k = snap.data ?? const {};
        final items = <Widget>[
          if (k['listings'] != null) stat('Tin đăng', '${k['listings']}', Icons.inventory_2_outlined, to: 'listings'),
          if (k['members'] != null) stat('Thành viên', '${k['members']}', Icons.people_outline, to: 'members'),
        ];
        return items.isEmpty ? const SizedBox.shrink() : section('Toàn sàn', grid(items));
      }),
      section('Lối tắt', Wrap(spacing: 10, runSpacing: 10, children: [
        for (final t in tools)
          if (shell?.allowed(_adminGroups.expand((g) => g.items).firstWhere((i) => i.id == t.$1)) ?? false)
            ActionChip(
              avatar: Icon(t.$3, size: 18, color: brand),
              label: Text(t.$2),
              backgroundColor: Colors.white,
              side: const BorderSide(color: line),
              onPressed: () => widget.onOpen(t.$1),
            ),
      ])),
      if (s.can('audit.view')) FutureBuilder<List<dynamic>>(future: activity, builder: (context, snap) {
        final rows = (snap.data ?? const []).take(8).toList();
        return section('Hoạt động gần đây', card(
          child: rows.isEmpty
            ? Text(snap.connectionState == ConnectionState.done ? 'Chưa có hoạt động nào được ghi lại.' : 'Đang tải…',
                style: const TextStyle(color: muted))
            : Column(children: [
                for (final r in rows) ListTile(
                  dense: true, contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history, size: 20, color: muted),
                  title: Text('${(r as Map)['label'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${r['detail'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                Align(alignment: Alignment.centerRight,
                  child: TextButton(onPressed: () => widget.onOpen('audit'), child: const Text('Xem tất cả'))),
              ]),
        ));
      }),
    ]);
  }
}
