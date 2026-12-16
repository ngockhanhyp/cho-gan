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

    List<Map<String, dynamic>> purchases() => [
      for (final thread in threads)
        if (thread['buyer_id'] == user.id &&
            (thread['appointments'] as List?)?.any((row) =>
                row['status'] == 'completed') == true)
          thread,
    ]..sort((a, b) => inboxUpdates.timestamp(b).compareTo(inboxUpdates.timestamp(a)));

    void openPurchases() {
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Scaffold(
        appBar: AppBar(title: const PassyText('Đã mua')),
        body: ValueListenableBuilder<int>(
          valueListenable: inboxRevision,
          builder: (context, _, _) {
            final rows = db.auth.currentUser?.id == user.id ? purchases() : <Map<String, dynamic>>[];
            return PageBody(maxWidth: 820, children: [
              if (rows.isEmpty)
                const ListTile(title: PassyText('Chưa có giao dịch mua hoàn tất')),
              for (final thread in rows) ...[
                ListTile(
                  leading: ListingImage(path: thread['listings']['image_path'] ?? '', size: 48),
                  title: MarketplaceListingTitle(thread['listings'] as Map<String, dynamic>),
                  subtitle: PassyText(inboxCounterpart(thread, user.id)),
                  onTap: () => openChatListing(context, thread),
                  trailing: IconButton(
                    tooltip: tr('Trò chuyện'),
                    icon: const Icon(Icons.chat_bubble_outline),
                    onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
                      builder: (_) => Chat(thread: thread,
                        onRead: () => inboxUpdates.markRead(thread['id'] as String),
                        onMeetingRead: () => inboxUpdates.markMeetingRead(thread['id'] as String)),
                    )),
                  ),
                ),
                const Divider(height: 1),
              ],
            ]);
          },
        ),
      )));
    }

    Future<void> openSettings() async {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AccountSettingsPage()),
      );
      if (mounted) await refresh();
    }

    Future<void> openListings({
      required bool own,
      String? status,
      bool donation = false,
    }) async {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _AccountListingsPage(
            title: own
                ? (donation ? 'Cho tặng' : 'Tin của tôi')
                : 'Món đã lưu',
            items: own
                ? mine.where((item) => listingIsGift(item) == donation).toList()
                : saved,
            own: own,
            inquiryRevision: own ? inboxRevision : null,
            inquiryCount: own ? (item) => listingInquiryCount(item['id']) : null,
            onInquiries: own ? (item) => openInbox(listing: item) : null,
            initialStatus: status,
            onPost: own ? () => compose(donation: donation) : null,
            reload: () async {
              await refresh();
              if (!mounted || db.auth.currentUser?.id != user.id) return [];
              return listings
                  .where(
                    (item) => own
                        ? item['owner_id'] == user.id &&
                              listingIsGift(item) == donation
                        : favorites.contains(item['id']),
                  )
                  .toList();
            },
          ),
        ),
      );
      if (mounted) await refresh();
    }

    const sections = [
      (Icons.sell_outlined, 'Tin của tôi'),
      (Icons.inventory_2_outlined, 'Ký gửi'),
      (Icons.volunteer_activism_outlined, 'Cho tặng'),
      (Icons.groups_outlined, 'Cộng đồng'),
    ];
    final donation = accountSection == 2;
    final recent = mine
        .where((item) => !listingReadOnly(item) && listingIsGift(item) == donation)
        .take(4)
        .toList();
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Quản lý của tôi'),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 450 ? 4 : 2;
            final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, section) in sections.indexed)
                  SizedBox(
                    width: width,
                    child: ChoiceChip(
                      avatar: Icon(section.$1, size: 17),
                      label: PassyText(section.$2),
                      selected: accountSection == i,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => accountSection = i),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        if (accountSection == 1)
          ConsignmentPage(
            key: ValueKey(user.id),
            historyOnly: true,
            embedded: true,
          )
        else if (accountSection == 3)
          CommunitiesPage(key: ValueKey(user.id), embedded: true)
        else ...[
          SectionTitle(
            donation ? 'Tin cho tặng gần đây' : 'Tin đăng gần đây',
            trailing: TextButton(
              onPressed: () => openListings(own: true, donation: donation),
              child: const PassyText('Xem tất cả'),
            ),
          ),
          if (recent.isEmpty)
            const ListTile(
              leading: Icon(Icons.inbox_outlined),
              title: PassyText('Chưa có món đồ'),
            )
          else
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (index, item) in recent.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    _AccountListingRow(
                      item: item,
                      onOpen: () => openListing(item),
                      inquiryCount: listingInquiryCount(item['id']),
                      onInquiries: () => openInbox(listing: item),
                      onDelete: !listingReadOnly(item)
                          ? () async {
                              if (await confirmDeleteListing(context, item) && mounted) await refresh();
                            }
                          : null,
                      onEdit: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => EditListing(item: item),
                          ),
                        );
                        if (mounted) await refresh();
                      },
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
        _AccountMenuGroup(
          title: 'Đóng góp cộng đồng',
          items: [
            _AccountMenuAction(Icons.volunteer_activism_outlined, 'Đóng góp của tôi',
                () => Navigator.pushNamed(context, '/donation')),
          ],
        ),
        if (staff.hasConsole) ...[
          _AccountMenuGroup(
            title: 'Quản trị',
            items: [
              _AccountMenuAction(
                Icons.space_dashboard_outlined,
                'Trung tâm quản trị',
                () async {
                  await Navigator.pushNamed(context, '/admin');
                  if (mounted) await refreshStaff();
                },
                count: staff.total,
                highlight: true,
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        _AccountMenuGroup(
          title: 'Cài đặt và hỗ trợ',
          items: [
            _AccountMenuAction(
              Icons.favorite_border,
              'Món đã lưu',
              () => openListings(own: false),
              count: saved.length,
            ),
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
              try {
                await unregisterInboxPush();
                await db.auth.signOut();
                if (mounted) notice(context, 'Đã đăng xuất');
              } catch (error) {
                if (mounted) notice(context, friendly(error));
              }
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
                            staff.title ??
                                (staff.owner
                                    ? 'Quản trị viên cấp cao'
                                    : 'Nhân sự Passy'),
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
                      '${mine.where((item) => !listingIsGift(item) && item['status'] == 'available').length} đang bán',
                    ),
                    onPressed: () =>
                        openListings(own: true, status: 'available'),
                  ),
                  ActionChip(
                    label: PassyText(
                      '${mine.where((item) => !listingIsGift(item) && item['status'] == 'sold').length} đã bán',
                    ),
                    onPressed: () => openListings(own: true, status: 'sold'),
                  ),
                  ActionChip(
                    label: PassyText('${purchases().length} đã mua'),
                    onPressed: openPurchases,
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
          'Email đăng nhập không hiển thị trên hồ sơ. Bạn có thể sửa hoặc ẩn tin đăng trong mục “Tin của tôi”, hoặc xóa hẳn tài khoản và dữ liệu bằng nút “Xóa tài khoản” bên dưới.',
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
            onPressed: () {
              Navigator.pop(dialogContext);
              confirmDeleteOwnAccount();
            },
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFC62828)),
            child: const PassyText('Xóa tài khoản'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const PassyText('Đã hiểu'),
          ),
        ],
      ),
    );
  }

  /// Removes the photos and videos the user uploaded (storage only lets each
  /// person delete files in their own folder). Best effort: a file left over
  /// is no longer linked from any profile or visible listing.
  Future<void> _removeOwnStoredMedia(String userId) async {
    for (final bucket in ['listing-images', 'listing-videos']) {
      try {
        while (true) {
          final files = await db.storage.from(bucket).list(path: userId, searchOptions: const SearchOptions(limit: 100));
          final paths = [for (final f in files) if (f.id != null) '$userId/${f.name}'];
          if (paths.isEmpty) break;
          await db.storage.from(bucket).remove(paths);
          if (files.length < 100) break;
        }
      } catch (_) {}
    }
  }

  /// Self-service account deletion (required by Google Play for apps with
  /// accounts). The server deletes the account, or anonymises it when trades
  /// and chats must be kept for the other person.
  Future<void> confirmDeleteOwnAccount() async {
    final typed = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const PassyText('Xóa tài khoản Passy?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PassyText(
                'Hồ sơ, tin đăng và điểm đã lưu của bạn sẽ bị xóa và không khôi phục được. Tin nhắn đã gửi cho người khác được giữ ở dạng ẩn danh để họ còn đối chiếu giao dịch.',
              ),
              const SizedBox(height: 12),
              const PassyText('Gõ XÓA để xác nhận.'),
              TextField(
                controller: typed,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => setDialogState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const PassyText('Hủy'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC62828)),
              onPressed: typed.text.trim().toUpperCase() == 'XÓA'
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const PassyText('Xóa vĩnh viễn'),
            ),
          ],
        ),
      ),
    );
    typed.dispose();
    if (confirmed != true) return;
    try {
      await unregisterInboxPush();
      final userId = db.auth.currentUser?.id;
      await db.rpc('delete_my_account');
      if (userId != null) await _removeOwnStoredMedia(userId);
      await db.auth.signOut();
      if (mounted) notice(context, 'Đã xóa tài khoản của bạn.');
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    }
  }
}

class _AccountMenuAction {
  const _AccountMenuAction(
    this.icon,
    this.label,
    this.onTap, {
    this.count = 0,
    this.color,
    this.highlight = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int count;
  final Color? color;
  final bool highlight;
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
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (index, item) in items.indexed) ...[
                    if (index > 0) const Divider(height: 1, indent: 52),
                    _MovingRainbow(
                      enabled: item.highlight,
                      child: ListTile(
                        leading: Icon(item.icon, color: item.color),
                        title: PassyText(
                          item.label,
                          style: TextStyle(
                            color: item.color,
                            fontWeight: item.highlight ? FontWeight.w800 : null,
                          ),
                        ),
                        trailing: item.count > 0
                            ? Badge(backgroundColor: const Color(0xFFD32F2F), label: Text('${item.count}'))
                            : const Icon(Icons.chevron_right, color: muted),
                        onTap: item.onTap,
                      ),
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
    this.onDelete,
    this.inquiryCount = 0,
    this.onInquiries,
  });
  final Map<String, dynamic> item;
  final VoidCallback onOpen;
  final VoidCallback? onEdit, onInquiries, onDelete;
  final int inquiryCount;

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
        if (inquiryCount > 0 && onInquiries != null)
          TextButton.icon(
            onPressed: onInquiries,
            icon: const Icon(Icons.chat_bubble_outline, size: 15),
            label: PassyText('$inquiryCount người hỏi'),
          ),
      ],
    ),
    trailing: onEdit == null && onDelete == null
        ? const Icon(Icons.chevron_right)
        : PopupMenuButton<String>(
            tooltip: tr('Tùy chọn tin đăng'),
            onSelected: (action) {
              switch (action) {
                case 'edit': onEdit!();
                case 'delete': onDelete?.call();
                default: onOpen();
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'view',
                child: PassyText('Xem tin và trạng thái'),
              ),
              if (onEdit != null)
                const PopupMenuItem(value: 'edit', child: PassyText('Chỉnh sửa tin')),
              if (onDelete != null)
                PopupMenuItem(value: 'delete', child: Text(
                  'Xóa bài',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )),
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
    this.inquiryCount,
    this.inquiryRevision,
    this.onInquiries,
  });
  final String title;
  final List<Map<String, dynamic>> items;
  final bool own;
  final String? initialStatus;
  final Future<List<Map<String, dynamic>>> Function() reload;
  final Future<void> Function()? onPost;
  final ValueListenable<int>? inquiryRevision;
  final int Function(Map<String, dynamic>)? inquiryCount;
  final Future<void> Function(Map<String, dynamic>)? onInquiries;

  @override
  State<_AccountListingsPage> createState() => _AccountListingsPageState();
}

class _AccountListingsPageState extends State<_AccountListingsPage> {
  late List<Map<String, dynamic>> items = widget.items;
  late String? status = widget.initialStatus;
  String search = '';

  Widget listingRow(Map<String, dynamic> item) => _AccountListingRow(
    item: item,
    onOpen: () => open(item),
    inquiryCount: widget.inquiryCount?.call(item) ?? 0,
    onInquiries: widget.onInquiries == null || listingReadOnly(item) ? null : () async {
      await widget.onInquiries!(item);
      if (mounted) await reload();
    },
    onDelete: widget.own && !listingReadOnly(item)
        ? () async {
            if (await confirmDeleteListing(context, item) && mounted) await reload();
          }
        : null,
    onEdit: widget.own && !listingReadOnly(item)
        ? () => open(item, edit: true)
        : null,
  );

  Future<void> reload() async {
    final current = await widget.reload();
    if (mounted) setState(() => items = current);
  }

  Future<void> open(Map<String, dynamic> item, {bool edit = false}) async {
    await Navigator.push(
      context,
      edit
          ? MaterialPageRoute(builder: (_) => EditListing(item: item))
          : _listingDetailRoute(item),
    );
    if (mounted) await reload();
  }

  @override
  Widget build(BuildContext context) {
    final query = search.trim().toLowerCase();
    final visible = items
        .where(
          (item) =>
              (status == null ? item['status'] != 'hidden' : item['status'] == status) &&
              '${item['title'] ?? ''}'.toLowerCase().contains(query),
        )
        .toList();
    final filters = <String?, String>{
      null: 'Tất cả',
      'available': 'Đang bán',
      'reserved': 'Đang hẹn',
      'sold': 'Đã bán',
      'hidden': 'Đã xóa',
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
                    if (widget.inquiryRevision case final revision?)
                      ValueListenableBuilder<int>(
                        valueListenable: revision,
                        builder: (_, _, _) => listingRow(item),
                      )
                    else
                      listingRow(item),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Nền aurora: hai đốm màu mềm trôi chậm sau nội dung, để mục quan trọng nổi bật mà không chói.
class _MovingRainbow extends StatefulWidget {
  const _MovingRainbow({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  State<_MovingRainbow> createState() => _MovingRainbowState();
}

class _MovingRainbowState extends State<_MovingRainbow> with SingleTickerProviderStateMixin {
  late final AnimationController controller =
      AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat(reverse: true);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Widget blob(Alignment center, Color color) => Positioned.fill(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: center,
          radius: 0.9,
          colors: [color.withValues(alpha: 0.7), color.withValues(alpha: 0)],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (_, child) {
        final t = Curves.easeInOut.transform(controller.value);
        return Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFFFDF7FF))),
          blob(Alignment(-1.0 + 1.6 * t, -0.6 + 0.4 * t), const Color(0xFFFF9FBF)),
          blob(Alignment(1.0 - 1.6 * t, 0.7 - 0.5 * t), const Color(0xFF9FD0FF)),
          child!,
        ]);
      },
    );
  }
}
