part of 'passy_admin.dart';

/// Hồ sơ thành viên cho quản trị: ảnh, thống kê, tin đăng gần đây và các thao tác theo quyền.
class _MemberDetailPage extends StatefulWidget {
  const _MemberDetailPage({required this.owner, required this.memberId, required this.name});
  final _OwnerConsoleState owner;
  final String memberId, name;
  @override
  State<_MemberDetailPage> createState() => _MemberDetailPageState();
}

class _MemberDetailPageState extends State<_MemberDetailPage> {
  late Future<Map<String, dynamic>> profile = load();

  Future<Map<String, dynamic>> load() async =>
      Map<String, dynamic>.from(await db.rpc('staff_member_profile', params: {'member': widget.memberId}) as Map);

  void reload() => setState(() => profile = load());

  Map get row => {'row_id': widget.memberId, 'label': widget.name};

  Widget stat(String label, Object? value) => Expanded(child: Column(children: [
    Text('${value ?? 0}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ink)),
    const SizedBox(height: 2),
    Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: muted)),
  ]));

  @override
  Widget build(BuildContext context) {
    final o = widget.owner;
    final self = widget.memberId == db.auth.currentUser?.id;
    return Scaffold(
      appBar: AppBar(title: Text(widget.name), actions: [
        IconButton(tooltip: 'Tải lại', onPressed: reload, icon: const Icon(Icons.refresh)),
      ]),
      body: FutureBuilder<Map<String, dynamic>>(
        future: profile,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return Center(child: TextButton(
            onPressed: reload, child: Text('${friendly(snapshot.error!)} · Thử lại')));
          final p = snapshot.data!;
          final suspended = p['suspended'] as Map?;
          final listings = List<Map>.from(p['recent_listings'] as List);
          return PageBody(maxWidth: 720, children: [
            Row(children: [
              Avatar(name: '${p['name']}', size: 72, path: p['avatar'] as String?),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p['name']}', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 2),
                Text([
                  if ('${p['area'] ?? ''}'.isNotEmpty) displayMarketArea('${p['area']}'),
                  'Tham gia ${staffDate(p['joined_at'])}',
                ].join(' · '), style: const TextStyle(color: muted)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  if (p['is_staff'] == true) const Chip(label: Text('Nhân sự Passy'), visualDensity: VisualDensity.compact),
                  if (suspended != null) Chip(
                    label: const Text('Đang bị khóa'), visualDensity: VisualDensity.compact,
                    backgroundColor: Theme.of(context).colorScheme.errorContainer),
                ]),
              ])),
            ]),
            if (suspended != null) Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Khóa từ ${staffDate(suspended['since'])} · Lý do: ${suspended['reason']}',
                style: const TextStyle(color: muted)),
            ),
            const SizedBox(height: 16),
            Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8), child: Row(children: [
              stat('Tin đăng', p['listings_total']),
              stat('Đang hiển thị', p['listings_active']),
              stat('Đã ẩn/xóa', p['listings_hidden']),
              stat('Bị báo cáo', p['reports_received']),
            ]))),
            Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8), child: Row(children: [
              stat('Hỏi mua', p['chats_as_buyer']),
              stat('Được hỏi', p['chats_as_seller']),
              stat('Đánh giá', p['reviews_count']),
              stat('Điểm TB', p['reviews_avg'] ?? '—'),
            ]))),
            const SizedBox(height: 8),
            if (!self) Wrap(spacing: 8, runSpacing: 8, children: [
              if (o.can('staff.manage')) OutlinedButton.icon(
                icon: const Icon(Icons.badge_outlined), label: const Text('Phân quyền'),
                onPressed: () async {
                  await editMemberRoles(context, widget.memberId, widget.name);
                  if (mounted) reload();
                }),
              if (o.can('members.suspend')) OutlinedButton.icon(
                icon: Icon(suspended == null ? Icons.lock_outline : Icons.lock_open_outlined),
                label: Text(suspended == null ? 'Khóa tài khoản' : 'Mở khóa tài khoản'),
                onPressed: () async {
                  await o.setSuspension(row, suspended == null);
                  if (mounted) reload();
                }),
              if (o.can('members.delete')) OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline), label: const Text('Xóa tài khoản…'),
                style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                onPressed: () async {
                  await o.deleteAccount(row);
                  if (mounted) reload();
                }),
            ]),
            const SizedBox(height: 16),
            Text('Tin đăng gần đây', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (listings.isEmpty) const Text('Thành viên chưa đăng tin nào.', style: TextStyle(color: muted)),
            for (final l in listings) ListTile(
              contentPadding: EdgeInsets.zero,
              leading: ClipRRect(borderRadius: BorderRadius.circular(8),
                child: ListingImage(path: '${l['image_path'] ?? ''}', size: 56)),
              title: Text('${l['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text([money(l['price']), staffDate(l['created_at']), if (l['moderated'] == true) 'Đã ẩn do kiểm duyệt'].join(' · ')),
              trailing: StatusBadge('${l['status']}'),
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => ListingLink(id: '${l['id']}')));
                if (mounted) reload();
              },
            ),
          ]);
        },
      ),
    );
  }
}

/// Tổng quan hội thoại: tin đăng, hai bên, số tin nhắn. Nội dung chỉ mở sau khi nhập lý do và được ghi nhật ký.
class _ConversationDetailPage extends StatelessWidget {
  const _ConversationDetailPage({required this.owner, required this.id, required this.info});
  final _OwnerConsoleState owner;
  final String id;
  final Map info;

  Widget person(BuildContext context, String role, Map who) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Avatar(name: '${who['name']}', size: 44, path: who['avatar'] as String?),
    title: Text('${who['name']}'),
    subtitle: Text(role),
    trailing: owner.can('members.view') ? const Icon(Icons.chevron_right) : null,
    onTap: owner.can('members.view') ? () => Navigator.push(context, MaterialPageRoute(
      builder: (_) => _MemberDetailPage(owner: owner, memberId: '${who['id']}', name: '${who['name']}'))) : null,
  );

  @override
  Widget build(BuildContext context) {
    final listing = Map.from(info['listing'] as Map);
    return Scaffold(
      appBar: AppBar(title: const Text('Hội thoại')),
      body: PageBody(maxWidth: 720, children: [
        Card(child: ListTile(
          contentPadding: const EdgeInsets.all(12),
          leading: ClipRRect(borderRadius: BorderRadius.circular(8),
            child: ListingImage(path: '${listing['image_path'] ?? ''}', size: 64)),
          title: Text('${listing['title']}', maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(money(listing['price'])),
          trailing: StatusBadge('${listing['status']}'),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ListingLink(id: '${listing['id']}'))),
        )),
        const SizedBox(height: 8),
        person(context, 'Người hỏi mua', Map.from(info['buyer'] as Map)),
        person(context, 'Người bán', Map.from(info['seller'] as Map)),
        const Divider(height: 24),
        Text('${info['message_count'] ?? 0} tin nhắn · bắt đầu ${staffDate(info['created_at'])}'
            '${info['last_message_at'] == null ? '' : ' · mới nhất ${staffDate(info['last_message_at'])}'}',
          style: const TextStyle(color: muted)),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.forum_outlined),
          label: const Text('Đọc nội dung hội thoại'),
          onPressed: () => Navigator.pop(context, true),
        ),
        const SizedBox(height: 6),
        const Text('Mở nội dung cần nhập lý do và được ghi vào nhật ký quản trị.',
          style: TextStyle(fontSize: 12, color: muted)),
      ]),
    );
  }
}
