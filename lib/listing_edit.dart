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

class _EditPhoto {
  _EditPhoto.stored(this.path) : bytes = null, mime = null, captured = false;
  _EditPhoto.fresh(this.bytes, this.mime, {this.captured = false}) : path = null;
  final String? path;
  final Uint8List? bytes;
  final String? mime;
  final bool captured;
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
  bool selectedPin = false, exactPlace = false;
  late bool acceptsOffers;
  String reason = '';
  final form = GlobalKey<FormState>();
  bool busy = false, picking = false, photosReady = false;
  final photos = <_EditPhoto>[];
  List<String> originalPaths = [];
  static const photoLimit = 10;

  List<String> pathsOf(Map? row) => [
    if ((row?['image_path'] as String?)?.isNotEmpty == true) row!['image_path'] as String,
    ...((row?['additional_image_paths'] as List?) ?? const []).whereType<String>(),
  ];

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
    loadPhotos();
  }

  Future<void> loadPhotos() async {
    var paths = pathsOf(widget.item);
    if (!widget.item.containsKey('additional_image_paths') && !widget.asOwner) {
      try {
        final row = await db.from('listings').select('image_path,additional_image_paths')
            .eq('id', widget.item['id']).maybeSingle();
        if (row != null) paths = pathsOf(row);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      originalPaths = paths;
      photos..clear()..addAll(paths.map(_EditPhoto.stored));
      photosReady = true;
    });
  }

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    price.dispose();
    super.dispose();
  }

  Future<void> pick({bool camera = false}) async {
    if (picking || busy || photos.length >= photoLimit) return;
    setState(() => picking = true);
    try {
      if (camera) {
        final photo = await capturePassyMedia();
        if (photo == null || !mounted) return;
        setState(() => photos.add(_EditPhoto.fresh(photo.bytes, photo.mime, captured: true)));
        return;
      }
      final picked = await pickMixedPassyMedia(limit: photoLimit - photos.length, imagesOnly: true);
      if (!mounted) return;
      final prepared = picked.files.where((f) => f.mime.startsWith('image/')).take(photoLimit - photos.length);
      setState(() => photos.addAll(prepared.map((f) => _EditPhoto.fresh(f.bytes, f.mime))));
      if (picked.notice != null) notice(context, picked.notice!);
    } on FormatException catch (e) {
      if (mounted) notice(context, e.message);
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> save() async {
    if ((!widget.asOwner && listingReadOnly(widget.item)) || !form.currentState!.validate()) return;
    if (!photosReady) { notice(context, 'Đang tải ảnh của tin, thử lại sau giây lát.'); return; }
    if (photos.isEmpty) { notice(context, 'Tin cần ít nhất một ảnh.'); return; }
    setState(() => busy = true);
    final uploaded = <String>[];
    try {
      final uid = db.auth.currentUser!.id;
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final bucket = db.storage.from('listing-images');
      final finalPaths = <String>[];
      for (final (index, photo) in photos.indexed) {
        if (photo.path != null) { finalPaths.add(photo.path!); continue; }
        final (:bytes, :mime) = index == 0
            ? await passyCoverPhoto((bytes: photo.bytes!, mime: photo.mime!))
            : (bytes: photo.bytes!, mime: photo.mime!);
        final extension = passyImageExtension(mime);
        final origin = photo.captured ? '-passy-capture' : '';
        var path = '$uid/$stamp-$index$origin.$extension';
        if (index == 0) {
          final thumbnail = await passyFeedThumbnail((bytes: bytes, mime: mime));
          if (thumbnail != null) {
            final markedPath = '$uid/$stamp-$index$origin-feed-v1.$extension';
            try {
              // The name keeps ".feed.jpg" so existing links stay valid; the
              // stored type (WebP or JPEG) is what browsers go by.
              await bucket.uploadBinary('$markedPath.feed.jpg', thumbnail.bytes,
                fileOptions: passyUploadOptions(thumbnail.mime));
              uploaded.add('$markedPath.feed.jpg');
              path = markedPath;
            } catch (_) {}
          }
        }
        await bucket.uploadBinary(path, bytes, fileOptions: passyUploadOptions(mime));
        uploaded.add(path);
        finalPaths.add(path);
      }
      final values = <String,dynamic>{
        if (pin != listingPin(widget.item) || selectedPin) ...publicPin(pin),
        if (area != widget.item['area']) 'area': area,
        'title': capitalizeOpening(title.text.trim()),
        'description': capitalizeOpening(description.text.trim()),
        'price': parseMarketPrice(price.text)!,
        'category': category.trim(),
        'accepts_offers': acceptsOffers,
        if (finalPaths.join('|') != originalPaths.join('|')) ...{
          'image_path': finalPaths.first,
          'additional_image_paths': finalPaths.skip(1).toList(),
        },
      };
      if (widget.asOwner) {
        values.addAll({'area': area.trim(), 'status': status});
        await db.rpc('staff_update_listing', params: {
          'target': widget.item['id'], 'changes': values,
          'version': widget.item['_version'], 'reason': reason,
        });
      } else {
        final updated = await db.from('listings').update(values).eq('id', widget.item['id'])
            .neq('status', 'hidden').eq('moderated', false).select('id').maybeSingle();
        if (updated == null) {
          if (uploaded.isNotEmpty) { try { await bucket.remove(uploaded); } catch (_) {} }
          if (mounted) notice(context, 'Tin này đã bị xóa hoặc không còn quyền sửa.');
          return;
        }
      }
      if (selectedPin && pin != null && mounted) {
        await _saveStagePlace(context, widget.item['id'], pin!, exactPlace);
        widget.item.remove('_stagePin');
      }
      widget.item.addAll(values);
      if (mounted) Navigator.pop(context, values);
    } catch (e) {
      if (uploaded.isNotEmpty) {
        try { await db.storage.from('listing-images').remove(uploaded); } catch (_) {}
      }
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

  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10, top: 6),
    child: PassyText(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
  );

  Widget photoStrip() => SizedBox(
    height: 100,
    child: ListView(scrollDirection: Axis.horizontal, children: [
      if (photos.length < photoLimit)
        OutlinedButton(
          onPressed: busy || picking || !photosReady ? null : pick,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.add_a_photo_outlined),
            const SizedBox(height: 6),
            Text('${photos.length}/$photoLimit'),
          ]),
        ),
      for (final (index, photo) in photos.indexed)
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: SizedBox(width: 100, height: 100, child: Stack(children: [
            Tooltip(
              message: index == 0 ? tr('Ảnh bìa') : tr('Đặt làm ảnh bìa'),
              child: InkWell(
                onTap: busy || picking || index == 0 ? null
                    : () => setState(() => photos.insert(0, photos.removeAt(index))),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: photo.path != null
                      ? ListingImage(path: photo.path!, size: 100)
                      : Image.memory(photo.bytes!, width: 100, height: 100, fit: BoxFit.cover),
                ),
              ),
            ),
            if (index == 0) const Positioned(bottom: 6, left: 6, child: Chip(label: PassyText('Ảnh bìa'))),
            Positioned(top: 0, right: 0, child: IconButton.filled(
              icon: const Icon(Icons.close, size: 17),
              onPressed: busy || picking ? null : () => setState(() => photos.removeAt(index)),
              tooltip: tr('Xóa ảnh'),
            )),
          ])),
        ),
    ]),
  );

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const PassyText('Chỉnh sửa tin')),
    bottomNavigationBar: widget.asOwner || !listingReadOnly(widget.item) ? SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Center(heightFactor: 1, child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 632),
          child: SizedBox(width: double.infinity, child: FilledButton(
            onPressed: busy || picking ? null : save,
            child: PassyText(busy ? 'Đang lưu…' : 'Lưu thay đổi'),
          )),
        )),
      ),
    ) : null,
    body: !widget.asOwner && listingReadOnly(widget.item)
        ? const Center(child: PassyText('Tin đã xóa chỉ có thể xem.'))
        : Form(
      key: form,
      child: PageBody(
        maxWidth: 680,
        children: [
          label('Ảnh món đồ'),
          if (photos.length < photoLimit)
            TextButton.icon(onPressed: busy || picking || !photosReady ? null : () => pick(camera: true),
              icon: const Icon(Icons.photo_camera_outlined), label: const Text('Chụp ảnh trong Passy')),
          photoStrip(),
          const SizedBox(height: 4),
          const PassyText('Chạm vào ảnh để đặt làm ảnh bìa, bấm × để gỡ ảnh.',
            style: TextStyle(color: muted, fontSize: 12)),
          const SizedBox(height: 20),
          label('Tên món đồ'),
          TextFormField(
            controller: title,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 160,
            validator: (v) => (v?.trim().length ?? 0) < 4 ? tr('Nhập ít nhất 4 ký tự') : null,
          ),
          const SizedBox(height: 8),
          label('Danh mục'),
          Wrap(
            spacing: 8, runSpacing: 8,
            children: [
              for (final v in {...categoryIcons.keys.skip(1), if (category.isNotEmpty) category})
                ChoiceChip(
                  label: PassyText(v),
                  selected: category == v,
                  showCheckmark: false,
                  selectedColor: ink,
                  labelStyle: TextStyle(color: category == v ? Colors.white : ink, fontWeight: FontWeight.w600),
                  onSelected: busy ? null : (_) => setState(() => category = v),
                ),
            ],
          ),
          const SizedBox(height: 24),
          label('Giá bán'),
          TextFormField(
            controller: price,
            keyboardType: TextInputType.number,
            inputFormatters: const [MarketPriceFormatter()],
            decoration: InputDecoration(hintText: tr('Nhập giá mong muốn'), suffixText: tr('đ')),
            validator: (v) {
              final n = parseMarketPrice(v ?? '');
              return n == null || n < 0 || n > 100000000000 ? tr('Nhập giá hợp lệ') : null;
            },
          ),
          CheckboxListTile(
            value: acceptsOffers,
            onChanged: busy ? null : (value) => setState(() => acceptsOffers = value ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: const PassyText('Nhận đề xuất giá'),
          ),
          const SizedBox(height: 16),
          label('Mô tả'),
          TextFormField(
            controller: description,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 4000,
            maxLines: 6,
            validator: (v) => (v?.trim().length ?? 0) < 10 ? tr('Mô tả ít nhất 10 ký tự') : null,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.place_outlined),
            title: const Text('Địa điểm giao dịch'),
            subtitle: Text(pin == null ? '${displayMarketArea(area)} · Chưa có ghim bản đồ' : '${displayMarketArea(area)} · Có ghim gần đúng'),
            trailing: const Icon(Icons.chevron_right),
            onTap: busy ? null : () async {
              var initial = pin;
              if (stageMap && !selectedPin && !widget.asOwner) {
                try {
                  final place = await db.rpc('stage_my_place', params: {'target': widget.item['id']}).maybeSingle();
                  initial = place == null ? null : LatLng((place['lat'] as num).toDouble(), (place['lng'] as num).toDouble());
                } catch (_) {
                  initial = null;
                }
                if (!context.mounted) return;
              }
              final choice = await pickListingPlace(context, currentArea: area, initial: initial);
              final selected = choice?.location;
              if (mounted && selected != null) setState(() {
                area = selected.area;
                pin = selected.point;
                selectedPin = stageMap && !widget.asOwner;
                exactPlace = false;
              });
            },
          ),
          if (selectedPin && pin != null)
            _publicPlaceSwitch(exactPlace, busy ? null : (v) => setState(() => exactPlace = v)),
          if (widget.asOwner) ...[
            DropdownButtonFormField<String>(initialValue: status,
              decoration: const InputDecoration(labelText: 'Trạng thái'),
              items: const [
                DropdownMenuItem(value: 'available', child: Text('Đang bán')),
                DropdownMenuItem(value: 'reserved', child: Text('Đang hẹn')),
                DropdownMenuItem(value: 'sold', child: Text('Đã bán')),
                DropdownMenuItem(value: 'hidden', child: Text('Đã xóa')),
              ],
              onChanged: (value) => status = value!),
            TextFormField(maxLength: 300,
              decoration: const InputDecoration(labelText: 'Lý do quản trị'),
              onChanged: (value) => reason = value.trim(),
              validator: (value) => reason.length < 5 ? 'Nhập ít nhất 5 ký tự' : null),
          ],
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
