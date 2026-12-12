part of 'cloud_app.dart';

bool listingReadOnly(Map<String, dynamic> item) =>
    item['status'] == 'hidden' || item['moderated'] == true;

Future<bool> confirmDeleteListing(
  BuildContext context,
  Map<String, dynamic> item, {
  bool asModerator = false,
  bool asSenior = false,
}) async {
  final owner = db.auth.currentUser?.id;
  if (owner == null || listingReadOnly(item) || (!asModerator && item['owner_id'] != owner)) {
    return false;
  }
  var reason = '';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const PassyText('Xóa bài đăng?'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const PassyText(
          'Tin sẽ rời bảng tin và chuyển vào mục Đã xóa. Lịch sử trò chuyện và giao dịch vẫn được giữ.',
        ),
        if (asModerator) TextField(
          maxLength: 300,
          decoration: const InputDecoration(labelText: 'Lý do quản trị'),
          onChanged: (value) => reason = value.trim(),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const PassyText('Quay lại')),
        TextButton(
          onPressed: () {
            if (asModerator && reason.length < 5) {
              notice(context, 'Nhập lý do quản trị từ 5 ký tự.');
              return;
            }
            Navigator.pop(dialog, true);
          },
          style: TextButton.styleFrom(foregroundColor: Theme.of(dialog).colorScheme.error),
          child: const PassyText('Xóa bài'),
        ),
      ],
    ),
  );
  if (!context.mounted || confirmed != true || db.auth.currentUser?.id != owner) return false;
  try {
    bool removed;
    if (asModerator) {
      try {
        final result = await db.rpc('staff_remove_market_listing',
            params: {'target': item['id'], 'reason': reason});
        removed = result == true;
      } on PostgrestException catch (error) {
        if (!asSenior || error.code != 'PGRST202') rethrow;
        final row = await db.rpc('owner_listing', params: {'target': item['id']});
        if (row != null && !listingReadOnly(Map<String, dynamic>.from(row))) {
          await db.rpc('owner_data', params: {
            'resource': 'listings', 'operation': 'update',
            'record_key': {'id': item['id']}, 'changes': {'status': 'hidden'},
            'version': row['_version'], 'reason': reason,
          });
          removed = true;
        } else {
          removed = false;
        }
      }
    } else {
      removed = await db.from('listings').update({'status': 'hidden'})
          .eq('id', item['id']).eq('owner_id', owner)
          .neq('status', 'hidden').eq('moderated', false).select('id').maybeSingle() != null;
    }
    if (!removed) {
      if (context.mounted) notice(context, 'Không tìm thấy bài đăng của bạn.');
      return false;
    }
    item['status'] = 'hidden';
    if (context.mounted) notice(context, 'Đã xóa bài đăng');
    return true;
  } catch (error) {
    if (context.mounted) {
      notice(context, error is PostgrestException && error.code == 'PGRST202'
          ? 'Quyền xóa tin của quản trị viên đang chờ cập nhật máy chủ.'
          : friendly(error));
    }
  }
  return false;
}

class EditListing extends StatefulWidget {
  final Map<String, dynamic> item;
  final bool asOwner;
  const EditListing({super.key, required this.item, this.asOwner = false});
  @override
  State<EditListing> createState() => _EditListing();
}

class _EditListing extends State<EditListing> {
  late final TextEditingController title, description, price;
  late String category, area, status;
  late LatLng? pin = listingPin(widget.item);
  late bool acceptsOffers;
  String reason = '';
  final form = GlobalKey<FormState>();
  bool busy = false;
  @override
  void initState() {
    super.initState();
    title = TextEditingController(text: widget.item['title']);
    description = TextEditingController(text: widget.item['description']);
    price = TextEditingController(text: groupMarketDigits('${widget.item['price']}'));
    category = widget.item['category'] as String;
    area = widget.item['area'] as String;
    status = widget.item['status'] as String;
    acceptsOffers = widget.item['accepts_offers'] == true;
  }

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    price.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if ((!widget.asOwner && listingReadOnly(widget.item)) || !form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final values = <String,dynamic>{
        if (pin != listingPin(widget.item)) ...publicPin(pin),
        if (area != widget.item['area']) 'area': area,
        'title': capitalizeOpening(title.text.trim()),
        'description': capitalizeOpening(description.text.trim()),
        'price': parseMarketPrice(price.text)!,
      };
      if (widget.asOwner) {
        values.addAll({'category': category.trim(), 'area': area.trim(),
          'status': status, 'accepts_offers': acceptsOffers});
        await db.rpc('owner_data', params: {
          'resource': 'listings', 'operation': 'update',
          'record_key': {'id': widget.item['id']}, 'changes': values,
          'version': widget.item['_version'], 'reason': reason,
        });
      } else {
        final updated = await db.from('listings').update(values).eq('id', widget.item['id'])
            .neq('status', 'hidden').eq('moderated', false).select('id').maybeSingle();
        if (updated == null) {
          if (mounted) notice(context, 'Tin này đã bị xóa hoặc không còn quyền sửa.');
          return;
        }
      }
      widget.item.addAll(values);
      if (mounted) Navigator.pop(context, values);
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> withdraw() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (await confirmDeleteListing(context, widget.item) && mounted) {
        Navigator.pop(context, const {'status': 'hidden'});
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const PassyText('Chỉnh sửa tin')),
    body: !widget.asOwner && listingReadOnly(widget.item)
        ? const Center(child: PassyText('Tin đã xóa chỉ có thể xem.'))
        : Form(
      key: form,
      child: PageBody(
        maxWidth: 680,
        children: [
              const PassyText(
                'Cập nhật tin đăng',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              const PassyText(
                'Giá và mô tả rõ ràng giúp hàng xóm quyết định nhanh hơn.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: title,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 160,
                decoration:  InputDecoration(labelText: tr('Tên món đồ')),
                validator: (v) =>
                    (v?.trim().length ?? 0) < 4 ? tr('Nhập ít nhất 4 ký tự') : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: price,
                keyboardType: TextInputType.number,
                inputFormatters: const [MarketPriceFormatter()],
                decoration:  InputDecoration(labelText: tr('Giá (đồng)')),
                validator: (v) {
                  final n = parseMarketPrice(v ?? '');
                  return n == null || n < 0 || n > 100000000000
                      ? tr('Nhập giá hợp lệ')
                      : null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: description,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 4000,
                maxLines: 6,
                decoration:  InputDecoration(labelText: tr('Mô tả')),
                validator: (v) => (v?.trim().length ?? 0) < 10
                    ? tr('Mô tả ít nhất 10 ký tự')
                    : null,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.place_outlined),
                title: const Text('Địa điểm giao dịch'),
                subtitle: Text(pin == null ? '${displayMarketArea(area)} · Chưa có ghim bản đồ' : '${displayMarketArea(area)} · Có ghim gần đúng'),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy ? null : () async {
                  final choice = await pickListingPlace(context, currentArea: area, initial: pin);
                  final selected = choice?.location;
                  if (mounted && selected != null) setState(() {
                    area = selected.area;
                    pin = selected.point;
                  });
                },
              ),
              if (widget.asOwner) ...[
                TextFormField(initialValue: category, maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Danh mục'),
                  onChanged: (value) => category = value,
                  validator: (value) => value!.trim().isEmpty ? 'Nhập danh mục' : null),
                DropdownButtonFormField<String>(initialValue: status,
                  decoration: const InputDecoration(labelText: 'Trạng thái'),
                  items: const [
                    DropdownMenuItem(value: 'available', child: Text('Đang bán')),
                    DropdownMenuItem(value: 'reserved', child: Text('Đang hẹn')),
                    DropdownMenuItem(value: 'sold', child: Text('Đã bán')),
                    DropdownMenuItem(value: 'hidden', child: Text('Đã xóa')),
                  ],
                  onChanged: (value) => status = value!),
                SwitchListTile(title: const Text('Cho phép trả giá'), value: acceptsOffers,
                  onChanged: (value) => setState(() => acceptsOffers = value)),
                TextFormField(maxLength: 300,
                  decoration: const InputDecoration(labelText: 'Lý do quản trị'),
                  onChanged: (value) => reason = value.trim(),
                  validator: (value) => reason.length < 5 ? 'Nhập ít nhất 5 ký tự' : null),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: busy ? null : save,
                child: PassyText(busy ? 'Đang lưu…' : 'Lưu thay đổi'),
              ),
              if (!widget.asOwner && status != 'hidden' && widget.item['owner_id'] == db.auth.currentUser?.id)
                TextButton.icon(onPressed: busy ? null : withdraw,
                  icon: const Icon(Icons.visibility_off_outlined), label: const Text('Xóa bài')),
        ],
      ),
    ),
  );
}

class ListingInquiries extends StatefulWidget {
  const ListingInquiries({super.key, required this.item});
  final Map<String, dynamic> item;

  @override
  State<ListingInquiries> createState() => _ListingInquiries();
}

class _ListingInquiries extends State<ListingInquiries> {
  late Future<List<Map<String, dynamic>>> inquiries = load();

  Future<List<Map<String, dynamic>>> load() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || uid != widget.item['owner_id']) return [];
    final rows = await db.from('conversations')
        .select('${_Home.inboxFields},messages(id,sender_id,body,created_at)')
        .eq('listing_id', widget.item['id'])
        .eq('seller_id', uid)
        .order('created_at', ascending: false, referencedTable: 'messages')
        .limit(1, referencedTable: 'messages');
    final prefs = await SharedPreferences.getInstance();
    if (uid != db.auth.currentUser?.id) return [];
    final result = [
      for (final row in rows)
        if (row['messages'] case [final Map message, ...])
          {
            ...row,
            'listings': row['listings'] ?? widget.item,
            'latest_message': message,
            'unread': message['sender_id'] != uid &&
                prefs.getString('passy.inbox.$uid.${row['id']}') != message['id'],
          },
    ];
    return result..sort((a, b) => ('${b['latest_message']['created_at']}')
        .compareTo('${a['latest_message']['created_at']}'));
  }

  Future<void> open(Map<String, dynamic> thread) async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || uid != thread['seller_id']) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || uid != db.auth.currentUser?.id) return;
    await Navigator.push(context, MaterialPageRoute<void>(
      builder: (_) => Chat(thread: thread, onLatestRead: (id) async {
        if (uid != db.auth.currentUser?.id) return;
        await prefs.setString('passy.inbox.$uid.${thread['id']}', id);
      }),
    ));
    if (mounted) setState(() => inquiries = load());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const PassyText('Người hỏi mua')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: inquiries,
      builder: (_, snapshot) => PageBody(
        maxWidth: 820,
        children: [
          ListTile(
            leading: ListingImage(path: widget.item['image_path'] ?? '', size: 48),
            title: MarketplaceListingTitle(widget.item),
            subtitle: StatusBadge(widget.item['status'] as String?),
          ),
          if (snapshot.connectionState != ConnectionState.done)
            const Center(child: CircularProgressIndicator())
          else if (snapshot.hasError)
            ListTile(
              title: PassyText(friendly(snapshot.error!)),
              trailing: IconButton(icon: const Icon(Icons.refresh),
                  onPressed: () => setState(() => inquiries = load())),
            )
          else if (snapshot.data!.isEmpty)
            const ListTile(title: PassyText('Chưa có người hỏi'))
          else
            for (final thread in snapshot.data!)
              ListTile(
                title: Text(capitalizeOpening(thread['buyer']?['name'] as String? ?? tr('Hàng xóm'))),
                subtitle: Text(capitalizeOpening(thread['latest_message']['body'] as String? ?? ''),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Icon(thread['unread'] == true ? Icons.circle : Icons.chevron_right,
                    size: thread['unread'] == true ? 9 : 20,
                    color: thread['unread'] == true ? brand : muted),
                onTap: () => open(thread),
              ),
        ],
      ),
    ),
  );
}

MaterialPageRoute<void> _listingDetailRoute(Map<String, dynamic> item) =>
    MaterialPageRoute(
      settings: RouteSettings(name: listingRoute(item['id'] as String)),
      builder: (_) => item.containsKey('description')
          ? Detail(item: item)
          : ListingLink(id: item['id'] as String),
    );

MaterialPageRoute<void> _listingLinkRoute(RouteSettings settings) =>
    MaterialPageRoute(
      settings: settings,
      builder: (_) => ListingLink(id: listingRouteKey(settings.name ?? '') ?? ''),
    );

class ListingLink extends StatefulWidget {
  final String id;
  const ListingLink({super.key, required this.id});
  @override
  State<ListingLink> createState() => _ListingLink();
}

class _ListingLink extends State<ListingLink> {
  late final Future<Map<String, dynamic>?> listing;
  @override
  void initState() {
    super.initState();
    listing = _loadAndNormalize();
  }

  Future<Map<String, dynamic>?> _loadAndNormalize() async {
    final item = await _load();
    if (mounted && kIsWeb && item != null) {
      final id = item['id'] as String;
      final uri = Uri.base;
      if (uri.path != publicListingUrl(uri, id).path || uri.fragment.isNotEmpty) {
        await SystemNavigator.routeInformationUpdated(uri: Uri.parse(listingRoute(id)), replace: true);
      }
    }
    return item;
  }

  Future<Map<String, dynamic>?> _load() async {
    final id = widget.id.toLowerCase();
    final query = db.from('listings').select('*,profiles!owner_id(name)');
    if (!listingUuid.hasMatch(id)) {
      if (!RegExp(r'^[0-9a-f]{8}$').hasMatch(id)) return null;
      final matches = await query
          .gte('id', '$id-0000-0000-0000-000000000000')
          .lte('id', '$id-ffff-ffff-ffff-ffffffffffff')
          .limit(2);
      return matches.length == 1 ? matches.single : null;
    }
    final visible = await query.eq('id', id).maybeSingle();
    if (visible != null || db.auth.currentUser == null) return visible;
    if (await db.rpc('has_permission', params: {'permission': 'listings.moderate'}) != true) return null;
    final row = await db.rpc('owner_listing', params: {'target': widget.id});
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  @override
  Widget build(BuildContext c) => FutureBuilder<Map<String, dynamic>?>(
    future: listing,
    builder: (c, s) {
      if (s.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (s.hasError || s.data == null) {
        return Scaffold(
          appBar: AppBar(title: const PassyText('Passy')),
          body: PageBody(
            children: [
              EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Không tìm thấy tin',
                text: 'Tin không còn hiển thị hoặc liên kết không hợp lệ.',
                action: TextButton(
                  onPressed: () => Navigator.pushNamedAndRemoveUntil(c, '/', (_) => false),
                  child: const PassyText('Về trang chủ'),
                ),
              ),
            ],
          ),
        );
      }
      return Detail(item: s.data!);
    },
  );
}
