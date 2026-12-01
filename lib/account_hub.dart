part of 'cloud_app.dart';

extension _AccountHub on _Home {
  Widget accountHub() {
    final user = db.auth.currentUser;
    if (user == null) {
      return PageBody(
        maxWidth: 820,
        children: [
          EmptyState(
            icon: Icons.person_outline_rounded,
            title: 'Chào hàng xóm!',
            text: 'Đăng nhập để đăng tin, lưu món đồ yêu thích và trò chuyện với người gần bạn.',
            action: FilledButton(
              onPressed: login,
              child: const PassyText('Đăng nhập / Tạo tài khoản'),
            ),
          ),
        ],
      );
    }
    final name = '${user.userMetadata?['name'] ?? 'Hàng xóm'}';
    final mine = listings.where((item) => item['owner_id'] == user.id).toList();
    final saved = listings
        .where((item) => favorites.contains(item['id']))
        .toList();

    Future<void> openSettings() async {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AccountSettingsPage()),
      );
      if (mounted) await refresh();
    }

    void openOrders() => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const ConsignmentPage(historyOnly: true),
      ),
    );

    Future<void> openListings({required bool own, String? status}) async {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _AccountListingsPage(
            title: own ? 'Tin của tôi' : 'Món đã lưu',
            items: own ? mine : saved,
            own: own,
            initialStatus: status,
            onPost: own ? compose : null,
            reload: () async {
              await refresh();
              if (!mounted || db.auth.currentUser?.id != user.id) return [];
              return listings
                  .where(
                    (item) => own
                        ? item['owner_id'] == user.id
                        : favorites.contains(item['id']),
                  )
                  .toList();
            },
          ),
        ),
      );
      if (mounted) await refresh();
    }

    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Quản lý của tôi'),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 560 ? 3 : 2;
            final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
            Widget shortcut(
              IconData icon,
              String label,
              String description,
              VoidCallback action, {
              int count = 0,
              bool featured = false,
            }) => SizedBox(
              width: width,
              child: _AccountShortcut(
                icon: icon,
                label: label,
                description: description,
                action: action,
                count: count,
                featured: featured,
              ),
            );
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                shortcut(
                  Icons.inventory_2_outlined,
                  'Ký gửi tại Passy',
                  'Theo dõi từng món trong đơn',
                  openOrders,
                  featured: true,
                ),
                shortcut(
                  Icons.sell_outlined,
                  'Tin của tôi',
                  '${mine.length} tin đăng',
                  () => openListings(own: true),
                ),
                shortcut(
                  Icons.chat_bubble_outline,
                  'Tin nhắn',
                  'Trao đổi và hẹn giao đồ',
                  () => go(2),
                  count: inboxUpdates.unreadCount,
                ),
                shortcut(
                  Icons.favorite_border,
                  'Món đã lưu',
                  '${saved.length} món để xem lại',
                  () => openListings(own: false),
                ),
                shortcut(
                  Icons.add_circle_outline,
                  'Đăng tin',
                  'Đăng bán hoặc cho tặng',
                  compose,
                ),
              ],
            );
          },
        ),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: 24),
          SectionTitle(
            'Tin đăng gần đây',
            trailing: TextButton(
              onPressed: () => openListings(own: true),
              child: const PassyText('Xem tất cả'),
            ),
          ),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, item) in mine.take(3).indexed) ...[
                  if (index > 0) const Divider(height: 1),
                  _AccountListingRow(
                    item: item,
                    onOpen: () => openListing(item),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );

    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (staff.isStaff) ...[
          _AccountMenuGroup(
            title: 'Vận hành Passy',
            items: [
              if (staff.consignments)
                _AccountMenuAction(
                  Icons.fact_check_outlined,
                  'Phê duyệt ký gửi',
                  () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ConsignmentPage(staffQueue: true),
                      ),
                    );
                    if (mounted) await refreshStaff();
                  },
                  count: staff.pendingConsignments,
                ),
              if (staff.reports)
                _AccountMenuAction(
                  Icons.flag_outlined,
                  'Quản trị báo cáo',
                  () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ModerationPage()),
                    );
                    if (mounted) await refreshStaff();
                  },
                  count: staff.pendingReports,
                ),
              if (staff.owner)
                _AccountMenuAction(
                  Icons.warehouse_outlined,
                  'Điểm tiếp nhận ký gửi',
                  () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ConsignmentWarehousesPage(),
                      ),
                    );
                  },
                ),
              if (staff.owner)
                _AccountMenuAction(
                  Icons.dashboard_outlined,
                  'Quản trị Passy',
                  () async {
                    await Navigator.pushNamed(context, '/admin');
                    if (mounted) await refreshStaff();
                  },
                ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        _AccountMenuGroup(
          title: 'Cài đặt và hỗ trợ',
          items: [
            _AccountMenuAction(
              Icons.manage_accounts_outlined,
              'Hồ sơ và bảo mật',
              openSettings,
            ),
            _AccountMenuAction(
              Icons.privacy_tip_outlined,
              'Quyền riêng tư và dữ liệu',
              () => openAccountPrivacy(user.id),
            ),
            _AccountMenuAction(
              Icons.verified_user_outlined,
              'Giao dịch an toàn',
              safetyTips,
            ),
            _AccountMenuAction(Icons.logout_rounded, 'Đăng xuất', () async {
              await db.auth.signOut();
              if (mounted) await refresh();
            }, color: const Color(0xFFC62828)),
          ],
        ),
      ],
    );

    return PageBody(
      maxWidth: 1120,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF24354A),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Avatar(name: name, size: 48, path: avatarPath(user)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PassyText(
                          name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        PassyText(
                          displayMarketArea(area),
                          style: const TextStyle(
                            color: Color(0xFFE2EBF4),
                            fontSize: 13,
                          ),
                        ),
                        if (staff.isStaff)
                          PassyText(
                            staff.owner
                                ? 'Quản trị viên cấp cao'
                                : 'Quản trị viên được ủy quyền',
                            style: const TextStyle(
                              color: Color(0xFFFFDCC7),
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Hồ sơ và bảo mật'),
                    color: Colors.white,
                    onPressed: openSettings,
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: PassyText(
                      '${mine.where((item) => item['status'] == 'available').length} đang bán',
                    ),
                    onPressed: () =>
                        openListings(own: true, status: 'available'),
                  ),
                  ActionChip(
                    label: PassyText(
                      '${mine.where((item) => item['status'] == 'sold').length} đã bán',
                    ),
                    onPressed: () => openListings(own: true, status: 'sold'),
                  ),
                  ActionChip(
                    label: const PassyText('Hồ sơ công khai'),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MemberPage(id: user.id, name: name),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 800) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [main, const SizedBox(height: 24), side],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: main),
                const SizedBox(width: 22),
                SizedBox(width: 300, child: side),
              ],
            );
          },
        ),
      ],
    );
  }

  void openAccountPrivacy(String userId) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const PassyText('Quyền riêng tư của bạn'),
        content: const PassyText(
          'Email đăng nhập không hiển thị trên hồ sơ. Bạn có thể sửa hoặc ẩn tin đăng trong mục “Tin của tôi”. Để yêu cầu xóa tài khoản và dữ liệu, vui lòng liên hệ quản trị viên theo hướng dẫn tại Chính sách riêng tư trên website.',
        ),
        actions: [
          TextButton(
            onPressed: () async {
              try {
                final prefs = await SharedPreferences.getInstance();
                for (final slot in ['Nhà', 'Nơi làm việc']) {
                  await prefs.remove('passy.center.$userId.$slot');
                }
                if (mounted) setState(() => browseCenter = null);
                if (dialogContext.mounted)
                  notice(
                    dialogContext,
                    'Đã xóa các tâm tìm kiếm trên thiết bị.',
                  );
              } catch (_) {
                if (dialogContext.mounted)
                  notice(dialogContext, 'Chưa xóa được. Vui lòng thử lại.');
              }
            },
            child: const Text('Xóa điểm Nhà và Nơi làm việc'),
          ),
          TextButton(
            onPressed: () async {
              try {
                await db
                    .from('seller_map_locations')
                    .delete()
                    .eq('owner_id', userId);
                if (dialogContext.mounted)
                  notice(
                    dialogContext,
                    'Đã gỡ vị trí người bán trên bản đồ cũ.',
                  );
              } catch (_) {
                if (dialogContext.mounted)
                  notice(
                    dialogContext,
                    'Chưa gỡ được vị trí. Vui lòng thử lại.',
                  );
              }
            },
            child: const Text('Gỡ ghim người bán trên bản đồ cũ'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const PassyText('Đã hiểu'),
          ),
        ],
      ),
    );
  }
}

class _AccountShortcut extends StatelessWidget {
  const _AccountShortcut({
    required this.icon,
    required this.label,
    required this.description,
    required this.action,
    required this.count,
    required this.featured,
  });

  final IconData icon;
  final String label, description;
  final VoidCallback action;
  final int count;
  final bool featured;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: featured ? const Color(0xFFFFF0E7) : Colors.white,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: action,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 118),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTheme(
                data: IconThemeData(
                  color: featured
                      ? const Color(0xFF9F461F)
                      : const Color(0xFF374E69),
                ),
                child: staffCountBadge(count, Icon(icon)),
              ),
              const SizedBox(height: 9),
              PassyText(
                label,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 3),
              PassyText(
                description,
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _AccountMenuAction {
  const _AccountMenuAction(
    this.icon,
    this.label,
    this.onTap, {
    this.count = 0,
    this.color,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int count;
  final Color? color;
}

class _AccountMenuGroup extends StatelessWidget {
  const _AccountMenuGroup({required this.title, required this.items});
  final String title;
  final List<_AccountMenuAction> items;

  @override
  Widget build(BuildContext context) => items.isEmpty
      ? const SizedBox.shrink()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(title),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (index, item) in items.indexed) ...[
                    if (index > 0) const Divider(height: 1, indent: 52),
                    ListTile(
                      leading: Icon(item.icon, color: item.color),
                      title: PassyText(
                        item.label,
                        style: TextStyle(color: item.color),
                      ),
                      trailing: item.count > 0
                          ? Badge(label: Text('${item.count}'))
                          : const Icon(Icons.chevron_right, color: muted),
                      onTap: item.onTap,
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
}

class _AccountListingRow extends StatelessWidget {
  const _AccountListingRow({
    required this.item,
    required this.onOpen,
    this.onEdit,
  });
  final Map<String, dynamic> item;
  final VoidCallback onOpen;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: ListingImage(path: item['image_path'] as String? ?? '', size: 54),
    title: MarketplaceListingTitle(
      item,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          money(item['price']),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 3),
        StatusBadge(item['status'] as String?),
      ],
    ),
    trailing: onEdit == null
        ? const Icon(Icons.chevron_right)
        : PopupMenuButton<String>(
            tooltip: tr('Tùy chọn tin đăng'),
            onSelected: (action) => action == 'edit' ? onEdit!() : onOpen(),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'view',
                child: PassyText('Xem tin và trạng thái'),
              ),
              PopupMenuItem(value: 'edit', child: PassyText('Chỉnh sửa tin')),
            ],
          ),
    onTap: onOpen,
  );
}

class _AccountListingsPage extends StatefulWidget {
  const _AccountListingsPage({
    required this.title,
    required this.items,
    required this.own,
    required this.initialStatus,
    required this.reload,
    this.onPost,
  });
  final String title;
  final List<Map<String, dynamic>> items;
  final bool own;
  final String? initialStatus;
  final Future<List<Map<String, dynamic>>> Function() reload;
  final Future<void> Function()? onPost;

  @override
  State<_AccountListingsPage> createState() => _AccountListingsPageState();
}

class _AccountListingsPageState extends State<_AccountListingsPage> {
  late List<Map<String, dynamic>> items = widget.items;
  late String? status = widget.initialStatus;
  String search = '';

  Future<void> reload() async {
    final current = await widget.reload();
    if (mounted) setState(() => items = current);
  }

  Future<void> open(Map<String, dynamic> item, {bool edit = false}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => edit ? EditListing(item: item) : Detail(item: item),
      ),
    );
    if (mounted) await reload();
  }

  @override
  Widget build(BuildContext context) {
    final query = search.trim().toLowerCase();
    final visible = items
        .where(
          (item) =>
              (status == null || item['status'] == status) &&
              '${item['title'] ?? ''}'.toLowerCase().contains(query),
        )
        .toList();
    final filters = <String?, String>{
      null: 'Tất cả',
      'available': 'Đang bán',
      'reserved': 'Đang hẹn',
      'sold': 'Đã bán',
      'hidden': 'Đã ẩn',
    };
    return Scaffold(
      appBar: AppBar(
        title: PassyText(widget.title),
        actions: [
          if (widget.onPost case final post?)
            TextButton.icon(
              onPressed: () async {
                await post();
                if (mounted) await reload();
              },
              icon: const Icon(Icons.add),
              label: const PassyText('Đăng tin'),
            ),
        ],
      ),
      body: PageBody(
        maxWidth: 840,
        children: [
          TextField(
            onChanged: (value) => setState(() => search = value),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: tr('Tìm theo tên món'),
            ),
          ),
          if (widget.own) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 5,
              children: [
                for (final filter in filters.entries)
                  ChoiceChip(
                    label: PassyText(filter.value),
                    selected: status == filter.key,
                    onSelected: (_) => setState(() => status = filter.key),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          if (visible.isEmpty)
            const EmptyState(
              icon: Icons.inbox_outlined,
              title: 'Chưa có món đồ',
              text: 'Không tìm thấy món phù hợp trong danh sách này.',
            )
          else
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (index, item) in visible.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    _AccountListingRow(
                      item: item,
                      onOpen: () => open(item),
                      onEdit: widget.own && item['moderated'] != true
                          ? () => open(item, edit: true)
                          : null,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
