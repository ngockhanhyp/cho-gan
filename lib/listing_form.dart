part of 'cloud_app.dart';

class Compose extends StatefulWidget {
  final String area;
  const Compose({
    super.key,
    required this.area,
    this.donation = false,
    this.existing,
  });
  final Map<String, dynamic>? existing;
  final bool donation;
  @override
  State<Compose> createState() => _Compose();
}

class _Compose extends State<Compose> {
  final title = TextEditingController(),
      price = TextEditingController(),
      description = TextEditingController();
  final form = GlobalKey<FormState>();
  LatLng? pickupPoint;
  String listingArea = '';
  String? pickupSource;
  String category = 'Gia dụng';
  String condition = 'Đã qua sử dụng - tốt';
  String transactionMode = 'Bán';
  final photos = <_EditPhoto>[];
  bool get editing => widget.existing != null;
  bool locationChanged = false;
  String? storedVideo, storedPoster;
  bool get hasVideo => storedVideo != null || video != null;
  late final String initialDescription, initialCondition;

  bool picking = false;
  static const galleryLimit = 10;
  bool enhancedListings = false;
  bool videoEnabled = false;
  PassyMediaFile? video;
  Uint8List? videoCover;
  bool acceptsOffers = false;
  int get photoLimit => enhancedListings ? galleryLimit : 1;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    final item = widget.existing;
    if (item != null) {
      title.text = item['title'];
      price.text = groupMarketDigits('${item['price']}');
      category = item['category'] == 'Cho tặng' ? 'Khác' : item['category'];
      transactionMode = listingIsGift(item) ? 'Cho tặng' : 'Bán';
      acceptsOffers = item['accepts_offers'] == true;
      listingArea = item['area'];
      pickupSource = 'Địa điểm hiện tại';
      final parts = splitListingDescription(item['description']);
      initialCondition = condition = parts.condition ?? condition;
      initialDescription = description.text = parts.body;
      storedVideo = item['video_path'];
      for (final path in [
        item['image_path'],
        ...?item['additional_image_paths'] as List?,
      ].whereType<String>()) {
        if (path.isEmpty) continue;
        if (storedVideo != null && isVideoCover(path)) {
          storedPoster = path;
        } else {
          photos.add(_EditPhoto.stored(path));
        }
      }
      enhancedListings = videoEnabled = true;
      return;
    }
    if (widget.donation) transactionMode = 'Cho tặng';
    final place = defaultAccountPlace(db.auth.currentUser);
    if (place != null) {
      listingArea = place.location.area;
      pickupPoint = place.location.point;
      pickupSource = place.label;
    }
    _checkListingFields();
    checkVideoSupport();
  }

  Future<void> changePickup() async {
    if (editing && !locationChanged) {
      try {
        final point = await db
            .rpc('stage_my_place', params: {'target': widget.existing!['id']})
            .maybeSingle();
        if (point != null) {
          pickupPoint = LatLng(
            (point['lat'] as num).toDouble(),
            (point['lng'] as num).toDouble(),
          );
        }
      } catch (error, stack) {
        reportPassyError(error, stack, 'listing_form:97');
        // A legacy listing can still be assigned a new location manually.
      }
      if (!mounted) return;
    }
    final selection = await pickListingPlace(
      context,
      currentArea: listingArea.isEmpty ? widget.area : listingArea,
      initial: pickupPoint,
    );
    final place = selection?.location;
    if (!mounted || place == null) return;
    setState(() {
      locationChanged = true;
      pickupPoint = place.point;
      listingArea = place.area;
      pickupSource = selection!.label;
    });
  }

  Future<void> _checkListingFields() async {
    try {
      await db
          .from('listings')
          .select('additional_image_paths,accepts_offers')
          .limit(0);
      if (mounted) setState(() => enhancedListings = true);
    } catch (error, stack) {
      reportPassyError(error, stack, 'listing_form:124');
      // Deploying the web app before the listing migration still allows single-photo posts.
    }
  }

  Future<void> checkVideoSupport() async {
    try {
      await db.from('listings').select('video_path').limit(0);
      if (mounted) setState(() => videoEnabled = true);
    } catch (error, stack) {
      reportPassyError(error, stack, 'listing_form:133');}
  }

  @override
  void dispose() {
    title.dispose();
    price.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> pick({bool camera = false}) async {
    if (picking ||
        busy ||
        (photos.length >= photoLimit &&
            (camera || !videoEnabled || hasVideo))) {
      return;
    }
    setState(() => picking = true);
    try {
      if (camera) {
        final photo = await capturePassyMedia();
        if (photo == null || !mounted) return;
        setState(
          () => photos.add(
            _EditPhoto.fresh(photo.bytes, photo.mime, captured: true),
          ),
        );
        return;
      }
      final picked = await pickMixedPassyMedia(
        limit: photoLimit - photos.length + (videoEnabled && !hasVideo ? 1 : 0),
        imagesOnly: !videoEnabled || hasVideo,
      );
      if (!mounted) return;
      final clips = picked.files.where(
        (file) => file.mime.startsWith('video/'),
      );
      final selectedVideo = clips.firstOrNull;
      final cover = selectedVideo == null
          ? null
          : await listingVideoPoster(selectedVideo.bytes, selectedVideo.mime);
      final prepared = picked.files
          .where((file) => file.mime.startsWith('image/'))
          .take(photoLimit - photos.length)
          .toList();
      if (!mounted) return;
      setState(() {
        if (selectedVideo != null) {
          video = selectedVideo;
          videoCover = cover;
        }
        photos.addAll(
          prepared.map((file) => _EditPhoto.fresh(file.bytes, file.mime)),
        );
      });
      if (selectedVideo != null && cover == null && photos.isEmpty) {
        notice(
          context,
          'Chưa lấy được ảnh bìa từ video này. Hãy chọn video khác hoặc thêm một ảnh.',
        );
      } else if (picked.notice != null) {
        notice(context, picked.notice!);
      } else if (clips.length > 1) {
        notice(
          context,
          'Mỗi tin nhận một video, video thêm sau chưa được dùng.',
        );
      }
    } on FormatException catch (e) {
      if (mounted) notice(context, e.message);
    } catch (e) {
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> submit() async {
    if (busy || picking || !form.currentState!.validate()) return;
    if ((!editing || locationChanged) &&
        (!isListingMarketArea(listingArea) || pickupPoint == null)) {
      notice(context, 'Chọn địa điểm giao dịch để tin hiện trên bản đồ.');
      return;
    }
    if (photos.isEmpty && !hasVideo) {
      notice(context, 'Hãy thêm ảnh hoặc video có thể tạo ảnh bìa.');
      return;
    }
    setState(() => busy = true);
    final paths = <String>[];
    final uploaded = <String>[];
    String? videoPath;
    try {
      final uid = db.auth.currentUser!.id;
      final original = widget.existing;
      final saveLocation = original == null || locationChanged;
      if (original != null &&
          (original['owner_id'] != uid || listingReadOnly(original))) {
        throw StateError('Listing unavailable');
      }
      if (photos.isEmpty && storedPoster == null && storedVideo != null) {
        final bytes = await db.storage
            .from('listing-videos')
            .download(storedVideo!);
        videoCover = await listingVideoPoster(
          bytes,
          storedVideo!.endsWith('.webm') ? 'video/webm' : 'video/mp4',
        );
      }
      if (photos.isEmpty && storedPoster == null && videoCover == null) {
        if (mounted) {
          notice(
            context,
            'Chưa lấy được ảnh bìa từ video này. Hãy chọn video khác hoặc thêm một ảnh.',
          );
        }
        return;
      }
      final exactPlace = saveLocation && await _readExactPickup(uid);
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final bucket = db.storage.from('listing-images');

      Future<void> uploadPhoto(
        Uint8List photoBytes,
        String photoMime,
        String stem, {
        required bool cover,
      }) async {
        final (:bytes, :mime) = cover
            ? await passyCoverPhoto((bytes: photoBytes, mime: photoMime))
            : (bytes: photoBytes, mime: photoMime);
        final thumbnail = cover
            ? await passyFeedThumbnail((bytes: bytes, mime: mime))
            : null;
        final extension = passyImageExtension(mime);
        var path = '$uid/$stem.$extension';
        if (thumbnail != null) {
          final markedPath = '$uid/$stem-feed-v1.$extension';
          // The name keeps ".feed.jpg" so existing links stay valid; the stored
          // type (WebP or JPEG) is what browsers go by.
          final thumbnailPath = '$markedPath.feed.jpg';
          try {
            await bucket.uploadBinary(
              thumbnailPath,
              thumbnail.bytes,
              fileOptions: passyUploadOptions(thumbnail.mime),
            );
            uploaded.add(thumbnailPath);
            path = markedPath;
          } catch (error, stack) {
            reportPassyError(error, stack, 'listing_form:283');
            // A thumbnail upload failure can still use the full-size cover.
          }
        }
        await bucket.uploadBinary(
          path,
          bytes,
          fileOptions: passyUploadOptions(mime),
        );
        uploaded.add(path);
        paths.add(path);
      }

      for (final (index, photo) in photos.indexed) {
        if (photo.path != null) {
          paths.add(photo.path!);
          continue;
        }
        final origin = photo.captured ? '-passy-capture' : '';
        await uploadPhoto(
          photo.bytes!,
          photo.mime!,
          '$stamp-$index$origin',
          cover: index == 0,
        );
      }
      if (photos.isEmpty && storedPoster != null) {
        paths.add(storedPoster!);
      } else if (photos.isEmpty) {
        // The poster is already encoded once by passy-photo.js.
        final poster = videoCover!;
        await uploadPhoto(
          poster,
          _listingImageMime(poster) ?? 'image/jpeg',
          '$stamp-video-cover',
          cover: true,
        );
      }
      if (video != null) {
        videoPath = await uploadPassyMedia('listing-videos', video!);
      }
      final fields = <String, dynamic>{
        'title': original != null && title.text == original['title']
            ? title.text
            : capitalizeOpening(title.text.trim()),
        'description':
            editing &&
                initialDescription == description.text &&
                initialCondition == condition
            ? original!['description']
            : 'Tình trạng: $condition\n\n${capitalizeOpening(description.text.trim())}',
        'price': transactionMode == 'Cho tặng'
            ? 0
            : parseMarketPrice(price.text)!,
        'category':
            original?['category'] == 'Cho tặng' &&
                category == 'Khác' &&
                transactionMode == 'Cho tặng'
            ? 'Cho tặng'
            : category,
        if (saveLocation) ...{'area': listingArea, ...publicPin(pickupPoint)},
        'image_path': paths.first,
        'additional_image_paths': paths.skip(1).toList(),
        'video_path': videoPath ?? storedVideo,
        'accepts_offers': transactionMode == 'Bán' && acceptsOffers,
      };
      String id;
      if (original == null) {
        final created = await db
            .from('listings')
            .insert({'owner_id': uid, ...fields})
            .select('id')
            .single();
        id = created['id'];
      } else {
        id = original['id'];
        final changes = sellerListingChanges(original, fields);
        if (changes.isNotEmpty || saveLocation) {
          // Check ownership and lifecycle even when the new point rounds to the same grid cell.
          if (changes.isEmpty) changes.addAll(publicPin(pickupPoint));
          await db
              .from('listings')
              .update(changes)
              .eq('id', id)
              .eq('owner_id', uid)
              .neq('status', 'hidden')
              .eq('moderated', false)
              .select('id')
              .single();
        }
        original.addAll(changes);
        if (saveLocation) original.remove('_stagePin');
      }
      uploaded.clear();
      videoPath = null;
      if (saveLocation && mounted) {
        await _saveStagePlace(context, id, pickupPoint!, exactPlace);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (videoPath != null) {
        try {
          await db.storage.from('listing-videos').remove([videoPath]);
        } catch (error, stack) {
          reportPassyError(error, stack, 'listing_form:386');}
      }
      if (uploaded.isNotEmpty) {
        try {
          await db.storage.from('listing-images').remove(uploaded);
        } catch (error, stack) {
          reportPassyError(error, stack, 'listing_form:391');}
      }
      if (mounted) notice(context, friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10, top: 6),
    child: PassyText(
      text,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
    ),
  );

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: PassyText(editing ? 'Chỉnh sửa tin' : 'Đăng món đồ')),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 632),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy || picking ? null : submit,
                child: PassyText(
                  editing
                      ? (busy ? 'Đang lưu…' : 'Lưu thay đổi')
                      : (busy ? 'Đang đăng…' : 'Đăng tin miễn phí'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    body: AbsorbPointer(
      absorbing: busy,
      child: Form(
        key: form,
        child: PageBody(
          maxWidth: 680,
          children: [
            label(videoEnabled ? 'Ảnh và video món đồ' : 'Ảnh món đồ'),
            if (photos.length < photoLimit)
              TextButton.icon(
                onPressed: busy || picking ? null : () => pick(camera: true),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Chụp ảnh trong Passy'),
              ),
            SizedBox(
              height: 100,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  if (photos.length < photoLimit || (videoEnabled && !hasVideo))
                    OutlinedButton(
                      onPressed: busy || picking ? null : pick,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.add_a_photo_outlined),
                          const SizedBox(height: 6),
                          Text(
                            videoEnabled && !hasVideo
                                ? 'Ảnh / video'
                                : '${photos.length}/$photoLimit',
                          ),
                        ],
                      ),
                    ),
                  if (hasVideo)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: SizedBox(
                        width: 100,
                        height: 100,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (storedVideo != null)
                              ListingImage(
                                path:
                                    storedPoster ??
                                    widget.existing!['image_path'],
                                size: 100,
                              )
                            else if (videoCover != null)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.memory(
                                  videoCover!,
                                  fit: BoxFit.cover,
                                ),
                              )
                            else
                              const ColoredBox(color: Color(0xFFF2F2F2)),
                            const Center(
                              child: Icon(
                                Icons.play_circle_fill,
                                color: Colors.white,
                                shadows: [Shadow(blurRadius: 4)],
                              ),
                            ),
                            if (photos.isEmpty && videoCover != null)
                              const Positioned(
                                left: 4,
                                bottom: 4,
                                child: Chip(label: Text('Ảnh bìa')),
                              ),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: IconButton.filled(
                                tooltip: 'Xóa video đã chọn',
                                icon: const Icon(Icons.close, size: 17),
                                onPressed: busy || picking
                                    ? null
                                    : () => setState(() {
                                        video = null;
                                        videoCover = null;
                                        storedVideo = null;
                                        storedPoster = null;
                                      }),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  for (final (index, photo) in photos.indexed)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Stack(
                        children: [
                          Tooltip(
                            message: index == 0
                                ? tr('Ảnh bìa')
                                : tr('Đặt làm ảnh bìa'),
                            child: InkWell(
                              onTap: busy || picking || index == 0
                                  ? null
                                  : () => setState(() {
                                      photos.insert(0, photos.removeAt(index));
                                    }),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: photo.path != null
                                    ? ListingImage(path: photo.path!, size: 100)
                                    : Image.memory(
                                        photo.bytes!,
                                        width: 100,
                                        height: 100,
                                        fit: BoxFit.cover,
                                      ),
                              ),
                            ),
                          ),
                          if (index == 0)
                            const Positioned(
                              bottom: 6,
                              left: 6,
                              child: Chip(label: PassyText('Ảnh bìa')),
                            ),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: IconButton.filled(
                              icon: const Icon(Icons.close, size: 17),
                              onPressed: busy || picking
                                  ? null
                                  : () =>
                                        setState(() => photos.removeAt(index)),
                              tooltip: tr('Xóa ảnh'),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (photos.length > 1)
              const PassyText(
                'Chạm vào ảnh để đặt làm ảnh bìa, bấm × để gỡ ảnh.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            const SizedBox(height: 20),
            TextFormField(
              controller: title,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 160,
              decoration: InputDecoration(
                hintText: tr('Ví dụ: Ghế gỗ còn mới, bàn học gấp gọn'),
              ),
              validator: (v) => (v?.trim().length ?? 0) < 4
                  ? tr('Nhập ít nhất 4 ký tự')
                  : null,
            ),
            const SizedBox(height: 8),
            label('Hình thức'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'Bán',
                  label: PassyText('Bán'),
                  icon: Icon(Icons.sell_outlined),
                ),
                ButtonSegment(
                  value: 'Cho tặng',
                  label: PassyText('Cho tặng'),
                  icon: Icon(Icons.volunteer_activism_outlined),
                ),
              ],
              selected: {transactionMode},
              onSelectionChanged: busy
                  ? null
                  : (selection) => setState(() {
                      transactionMode = selection.first;
                      if (transactionMode == 'Cho tặng') {
                        price.text = '0';
                      } else if (price.text == '0') {
                        price.clear();
                      }
                    }),
            ),
            const SizedBox(height: 20),
            label('Danh mục'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: categoryIcons.keys
                  .skip(1)
                  .map(
                    (v) => ChoiceChip(
                      label: PassyText(v),
                      selected: category == v,
                      showCheckmark: false,
                      selectedColor: ink,
                      labelStyle: TextStyle(
                        color: category == v ? Colors.white : ink,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => setState(() => category = v),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 24),
            label('Tình trạng món đồ'),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: condition,
              decoration: InputDecoration(
                helperMaxLines: 3,
                helperText: tr(
                  'Chọn đúng tình trạng và ghi rõ khuyết điểm trong mô tả.',
                ),
              ),
              items: const [
                DropdownMenuItem(value: 'Mới', child: PassyText('Mới')),
                DropdownMenuItem(
                  value: 'Đã qua sử dụng - như mới',
                  child: PassyText('Đã qua sử dụng - như mới'),
                ),
                DropdownMenuItem(
                  value: 'Đã qua sử dụng - tốt',
                  child: PassyText('Đã qua sử dụng - tốt'),
                ),
                DropdownMenuItem(
                  value: 'Đã qua sử dụng - có khuyết điểm',
                  child: PassyText('Đã qua sử dụng - có khuyết điểm'),
                ),
              ],
              onChanged: busy
                  ? null
                  : (value) {
                      if (value != null) setState(() => condition = value);
                    },
            ),
            const SizedBox(height: 24),
            if (transactionMode == 'Bán') ...[
              label('Giá bán'),
              TextFormField(
                controller: price,
                keyboardType: TextInputType.number,
                inputFormatters: const [MarketPriceFormatter()],
                decoration: InputDecoration(
                  hintText: tr('Nhập giá mong muốn'),
                  suffixText: tr('đ'),
                ),
                onChanged: (value) {
                  if (value == '0') {
                    setState(() => transactionMode = 'Cho tặng');
                  }
                },
                validator: (v) {
                  final n = parseMarketPrice(v ?? '');
                  return n == null || n <= 0 || n > 100000000000
                      ? tr('Nhập giá hợp lệ hoặc chọn Cho tặng')
                      : null;
                },
              ),
              if (enhancedListings)
                CheckboxListTile(
                  value: acceptsOffers,
                  onChanged: busy
                      ? null
                      : (value) {
                          setState(() => acceptsOffers = value ?? false);
                        },
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const PassyText('Nhận đề xuất giá'),
                ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 18),
                child: PassyText(
                  'Món này sẽ được đăng miễn phí.',
                  style: TextStyle(color: muted),
                ),
              ),
            const SizedBox(height: 24),
            label('Mô tả'),
            TextFormField(
              controller: description,
              textCapitalization: TextCapitalization.sentences,
              maxLines: 6,
              maxLength: editing && initialDescription.length > 3800
                  ? 4000
                  : 3800,
              decoration: InputDecoration(
                hintText: tr('Thời gian đã dùng và khuyết điểm (nếu có)…'),
              ),
              validator: (v) => editing && v == initialDescription
                  ? null
                  : (v?.trim().length ?? 0) < 10
                  ? tr('Mô tả ít nhất 10 ký tự')
                  : null,
            ),
            const SizedBox(height: 16),
            label('Địa điểm giao dịch'),
            Card(
              child: ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(
                  pickupSource == null
                      ? 'Chọn địa điểm giao dịch'
                      : '$pickupSource · ${displayMarketArea(listingArea)}',
                ),

                trailing: const Icon(Icons.chevron_right),
                onTap: busy ? null : changePickup,
              ),
            ),
            if (editing)
              TextButton.icon(
                onPressed: busy || picking
                    ? null
                    : () async {
                        if (await confirmDeleteListing(
                              context,
                              widget.existing!,
                            ) &&
                            mounted) {
                          Navigator.pop(context, true);
                        }
                      },
                icon: const Icon(Icons.visibility_off_outlined),
                label: const PassyText('Xóa bài'),
              ),
          ],
        ),
      ),
    ),
  );
}

bool isVideoCover(String path) =>
    RegExp(r'-video-cover(-feed-v1)?\.(jpg|jpeg|png|webp)$').hasMatch(path);

({String? condition, String body}) splitListingDescription(String text) {
  final match = RegExp(
    r'^Tình trạng: (Mới|Đã qua sử dụng - (?:như mới|tốt|có khuyết điểm))\r?\n\r?\n',
  ).firstMatch(text);
  return (condition: match?.group(1), body: text.substring(match?.end ?? 0));
}

Map<String, dynamic> sellerListingChanges(
  Map original,
  Map<String, dynamic> fields,
) {
  const allowed = {
    'title',
    'description',
    'price',
    'category',
    'area',
    'pickup_lat',
    'pickup_lng',
    'image_path',
    'additional_image_paths',
    'video_path',
    'accepts_offers',
  };
  return {
    for (final entry in fields.entries)
      if (allowed.contains(entry.key) &&
          !(entry.value is List
              ? listEquals(entry.value as List, original[entry.key] as List?)
              : entry.value == original[entry.key]))
        entry.key: entry.value,
  };
}

class SellerEditor extends StatefulWidget {
  const SellerEditor({super.key, required this.item});
  final Map<String, dynamic> item;
  @override
  State<SellerEditor> createState() => _SellerEditorState();
}

class _SellerEditorState extends State<SellerEditor> {
  late Future<bool> ready = load();
  Future<bool> load() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return false;
    final row = await db
        .from('listings')
        .select()
        .eq('id', widget.item['id'])
        .eq('owner_id', uid)
        .maybeSingle();
    if (!mounted ||
        row == null ||
        listingReadOnly(row) ||
        db.auth.currentUser?.id != uid) {
      return false;
    }
    widget.item.addAll(row);
    return true;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: ready,
    builder: (context, snapshot) {
      if (snapshot.data == true) {
        return Compose(area: widget.item['area'], existing: widget.item);
      }
      return Scaffold(
        appBar: AppBar(title: const PassyText('Chỉnh sửa tin')),
        body: Center(
          child: snapshot.hasError
              ? TextButton(
                  onPressed: () => setState(() => ready = load()),
                  child: const Text('Chưa tải được tin · Thử lại'),
                )
              : snapshot.hasData
              ? const Text('Tin này đã bị xóa hoặc không còn quyền sửa.')
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}
