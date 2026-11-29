part of 'cloud_app.dart';

const districtWards = <String, List<String>>{
  'Cầu Giấy': ['Cầu Giấy', 'Nghĩa Đô', 'Yên Hòa'],
  'Ba Đình': ['Ba Đình', 'Ngọc Hà', 'Giảng Võ'],
  'Hoàn Kiếm': ['Hoàn Kiếm', 'Cửa Nam'],
  'Đống Đa': ['Đống Đa', 'Láng', 'Ô Chợ Dừa', 'Kim Liên', 'Văn Miếu - Quốc Tử Giám'],
  'Tây Hồ': ['Tây Hồ', 'Phú Thượng'],
  'Hai Bà Trưng': ['Hai Bà Trưng', 'Vĩnh Tuy', 'Bạch Mai'],
  'Long Biên': ['Long Biên', 'Bồ Đề', 'Việt Hưng', 'Phúc Lợi'],
  'Hoàng Mai': ['Hoàng Mai', 'Hoàng Liệt', 'Định Công', 'Tương Mai', 'Yên Sở'],
  'Thanh Xuân': ['Thanh Xuân', 'Khương Đình', 'Phương Liệt'],
};

const nearbyCenters = <String, LatLng>{
  'Cầu Giấy': LatLng(21.034, 105.792),
  'Ba Đình': LatLng(21.035, 105.821),
  'Hoàn Kiếm': LatLng(21.029, 105.854),
  'Đống Đa': LatLng(21.020, 105.829),
  'Tây Hồ': LatLng(21.070, 105.826),
  'Hai Bà Trưng': LatLng(21.004, 105.852),
  'Long Biên': LatLng(21.046, 105.898),
  'Hoàng Mai': LatLng(20.978, 105.851),
  'Thanh Xuân': LatLng(20.998, 105.807),
};

String marketDistrict(String area) {
  for (final group in districtWards.entries) {
    if (group.value.contains(area)) return group.key;
  }
  return area;
}

TileLayer marketTiles() => TileLayer(
  urlTemplate: const String.fromEnvironment(
    'PASSY_MAP_TILE_URL', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  ),
  userAgentPackageName: 'vn.id.passy',
);

Uri googleMapsUrl(String query, {bool directions = false}) => Uri.https(
  'www.google.com', directions ? '/maps/dir/' : '/maps/search/',
  {'api': '1', (directions ? 'destination' : 'query'): query},
);

Future<void> openGoogleMarketMap(BuildContext context, String area) async {
  final query = area == nationwideMarket ? 'Việt Nam'
      : area == hanoiMarket ? 'Hà Nội, Việt Nam'
      : '$area, ${marketProvince(area) == hanoiProvince ? 'Hà Nội, ' : ''}Việt Nam';
  if (googleEmbedEnabled) {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
      appBar: AppBar(title: Text(area), actions: [
        IconButton(tooltip: 'Mở Google Maps', icon: const Icon(Icons.open_in_new),
          onPressed: () => launchUrl(googleMapsUrl(query), mode: LaunchMode.externalApplication)),
      ]),
      body: googleMarketEmbed(query),
    )));
  } else {
    final opened = await launchUrl(googleMapsUrl(query), mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) notice(context, 'Chưa mở được Google Maps.');
  }
}

const marketSortLabels = {
  'default': 'Mặc định',
  'newest': 'Mới nhất',
  'low': 'Giá thấp trước',
  'high': 'Giá cao trước',
};

extension MarketHome on _Home {
  double stickyMapOffset() {
    final row = resultsRow.currentContext?.findRenderObject();
    final side = mapSidebar.currentContext?.findRenderObject();
    if (!feedScroll.hasClients || row is! RenderBox || side is! RenderBox ||
        !row.hasSize || !side.hasSize) return 0;
    final viewport = RenderAbstractViewport.of(row);
    final top = viewport.getOffsetToReveal(row, 0).offset;
    return (feedScroll.offset - top + 12).clamp(0.0,
      (row.size.height - side.size.height).clamp(0.0, double.infinity)).toDouble();
  }

  List<Map<String, dynamic>> refineMarketRows(List<Map<String, dynamic>> source) {
    final rows = source.where((row) => !availableOnly || row['status'] == 'available').toList();
    switch (marketSort) {
      case 'newest':
        rows.sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
      case 'low':
        rows.sort((a, b) => (a['price'] as num).compareTo(b['price'] as num));
      case 'high':
        rows.sort((a, b) => (b['price'] as num).compareTo(a['price'] as num));
    }
    return rows;
  }

  bool marketToolbarPinned() {
    final toolbar = marketToolbarAnchor.currentContext?.findRenderObject();
    final results = listingAnchor.currentContext?.findRenderObject();
    if (!feedScroll.hasClients || toolbar is! RenderBox || results is! RenderBox ||
        !toolbar.hasSize || !results.hasSize) return false;
    final viewport = RenderAbstractViewport.of(toolbar);
    final start = viewport.getOffsetToReveal(toolbar, 0).offset;
    final end = viewport.getOffsetToReveal(results, 0).offset + results.size.height;
    return feedScroll.offset > start && feedScroll.offset + toolbar.size.height < end;
  }

  Widget marketToolbar({bool pinned = false}) {
    final active = (transactionFilter != 'Tất cả' ? 1 : 0) +
        (marketSort != 'default' ? 1 : 0) + (availableOnly ? 1 : 0);
    return Material(
      color: Colors.white,
      elevation: pinned ? 2 : 0,
      surfaceTintColor: Colors.transparent,
      child: SizedBox(height: 54, child: Row(children: [
        Expanded(child: ListView(scrollDirection: Axis.horizontal,
          children: [
            for (final name in categories)
              Padding(padding: const EdgeInsets.only(right: 6),
                child: Center(child: ChoiceChip(
                  avatar: emoji(categoryIcons[name] ?? 'all', 18),
                  label: PassyText(name),
                  selected: category == name,
                  selectedColor: const Color(0xFFFFE5D5),
                  showCheckmark: false,
                  onSelected: (_) => setState(() => category = name),
                ))),
          ],
        )),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          onPressed: openMarketFilters,
          icon: const Icon(Icons.tune, size: 18),
          label: Text(active == 0 ? 'Lọc' : 'Lọc ($active)'),
        ),
      ])),
    );
  }

  Future<void> openMarketFilters() async {
    var selectedMode = transactionFilter;
    var selectedSort = marketSort;
    var onlyAvailable = availableOnly;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 500),
      builder: (sheet) => StatefulBuilder(builder: (context, update) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .68),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Bộ lọc', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                const Text('Loại giao dịch', style: TextStyle(fontWeight: FontWeight.w700)),
                Wrap(spacing: 8, children: [
                  for (final item in ['Tất cả', 'Bán', 'Quyên góp'])
                    ChoiceChip(label: Text(item), selected: selectedMode == item,
                      onSelected: (_) => update(() => selectedMode = item)),
                ]),
                const SizedBox(height: 12),
                const Text('Sắp xếp', style: TextStyle(fontWeight: FontWeight.w700)),
                Wrap(spacing: 8, children: [
                  for (final item in marketSortLabels.entries)
                    ChoiceChip(label: Text(item.value), selected: selectedSort == item.key,
                      onSelected: (_) => update(() => selectedSort = item.key)),
                ]),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Chỉ xem món còn giao dịch'),
                  value: onlyAvailable, onChanged: (value) => update(() => onlyAvailable = value)),
              ]),
            )),
            const Divider(height: 1),
            Padding(padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Row(children: [
                TextButton(onPressed: () => update(() {
                  selectedMode = 'Tất cả';
                  selectedSort = 'default';
                  onlyAvailable = false;
                }), child: const Text('Đặt lại')),
                const SizedBox(width: 8),
                Expanded(child: FilledButton(onPressed: () => Navigator.pop(sheet, true),
                  child: const Text('Áp dụng'))),
              ])),
          ]),
        ),
      )),
    );
    if (!mounted || applied != true) return;
    setState(() {
      transactionFilter = selectedMode;
      marketSort = selectedSort;
      availableOnly = onlyAvailable;
    });
  }

  Widget marketResults(List<Map<String,dynamic>> rows, bool wide) {
    final center = browseCenter;
    if (center == null) return listingSection(rows, wide);
    return _NearbyResults(center: center, radius: browseRadius, category: category,
      search: search, mode: transactionFilter, refreshVersion: refreshVersion,
      refine: refineMarketRows, list: (items) => listingSection(items, wide), onMove: (p) => setState(() => browseCenter = p));
  }

  Future<void> chooseCenter([String? slot, bool replace = false]) async {
    final account = db.auth.currentUser?.id;
    final prefs = await SharedPreferences.getInstance();
    final key = 'passy.center.$account.$slot';
    if (!mounted || account != db.auth.currentUser?.id) return;
    final stored = slot == null || account == null ? null : prefs.getStringList(key);
    final saved = stored != null && stored.length == 2 ? LatLng(double.parse(stored.first),double.parse(stored.last)) : null;
    final point = saved != null && !replace ? saved : await chooseMarketPoint(context,
      initial: saved ?? browseCenter ?? firstVisitPosition, title: slot == null ? 'Chọn tâm tìm kiếm' : 'Chọn vị trí · $slot');
    if (!mounted || point == null || account != db.auth.currentUser?.id) return;
    final rounded = listingPin(publicPin(point))!;
    if (slot != null && account != null) {
      await prefs.setStringList(key, [rounded.latitude.toString(), rounded.longitude.toString()]);
    }
    if (mounted) setState(() => browseCenter = rounded);
  }

  Widget nearbyMap(List<Map<String, dynamic>> visibleListings, {required bool wide, bool full = false}) {
    final publicListings = visibleListings.where(
      (row) => row['status'] == 'available',
    );
    final areaCenter = nearbyCenters[marketDistrict(area)];
    final allPins = _groupListingPins(publicListings);
    final center =
        browseCenter ??
        areaCenter ??
        (allPins.isEmpty
            ? const LatLng(21.0285, 105.8542)
            : allPins.keys.first);
    final radius = browseCenter == null ? 10 : browseRadius;
    final distance = const Distance();
    final groups = _ListingPinGroups.fromEntries(
      allPins.entries
          .where(
            (entry) =>
                distance.as(LengthUnit.Kilometer, center, entry.key) <= radius,
          )
          .take(12),
    );
    final zoom = radius == 3
        ? 13.0
        : radius == 10
        ? 11.5
        : 10.0;
    final previewGroups = _ListingPinGroups.fromEntries(groups.entries.take(6));
    final points = _mapListingPoints(groups);
    final previewPoints = _mapListingPoints(previewGroups);
    void openGroup(int index) =>
        _openMapListings(context, groups.values.elementAt(index), openListing);

    Widget mapView(bool preview) => interactiveMapEnabled
        ? GoogleListingsMap(
            key: ValueKey((center, zoom, preview ? previewPoints : points)),
            lat: center.latitude,
            lng: center.longitude,
            zoom: zoom,
            points: preview ? previewPoints : points,
            onGroup: openGroup,
            onMove: (_, _) {},
            preview: preview,
          )
        : FlutterMap(
            key: ValueKey((center, zoom)),
            options: MapOptions(
              initialCenter: center,
              initialZoom: zoom,
              interactionOptions: InteractionOptions(
                flags: preview ? InteractiveFlag.none : InteractiveFlag.all,
              ),
            ),
            children: [
              marketTiles(),
              MarkerLayer(
                markers: [
                    for (final (index, entry) in (preview ? previewGroups : groups).entries.indexed)
                    Marker(
                      point: entry.key,
                      width: 44,
                      height: 44,
                      child: GestureDetector(
                        onTap: preview ? null : () => openGroup(index),
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: ClipOval(
                              child: ListingImage(
                                path: entry.value.first['image_path'] ?? '',
                                size: 40,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SimpleAttributionWidget(
                source: Text('OpenStreetMap contributors'),
              ),
            ],
          );

    if (full) return mapView(false);

    return Card(
      margin: EdgeInsets.zero,
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE8E8E8)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => StatefulBuilder(builder: (screen, redraw) => Scaffold(
              appBar: AppBar(title: const PassyText('Bản đồ quanh bạn')),
              body: Column(children: [
                Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                  child: nearbyControls(() {
                    if (screen.mounted) redraw(() {});
                  })),
                Expanded(child: nearbyMap(visibleMarketRows(acrossAreas: browseCenter != null), wide: wide, full: true)),
              ]),
            )),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(7, 7, 7, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: SizedBox(
                  height: wide ? 166 : 148,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      IgnorePointer(child: mapView(true)),
                      if (previewGroups.isEmpty)
                        const IgnorePointer(
                          child: Center(
                            child: Icon(Icons.location_pin, color: brand, size: 32),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            ListTile(
              dense: true,
              title: const PassyText(
                'Bản đồ quanh bạn',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
              trailing: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }

  Widget nearbyControls(VoidCallback redraw) => Wrap(
    spacing: 8,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      OutlinedButton.icon(
        onPressed: () async { await chooseCenter(); redraw(); },
        icon: const Icon(Icons.near_me_outlined),
        label: PassyText(
          browseCenter == null ? 'Tìm quanh một điểm' : 'Đổi tâm tìm kiếm',
        ),
      ),
      TextButton.icon(
        onPressed: () async { await pickArea(); redraw(); },
        icon: const Icon(Icons.location_on_outlined),
        label: PassyText(area),
      ),
      if (db.auth.currentUser != null)
        PopupMenuButton<(String, bool)>(
          tooltip: 'Vị trí đã lưu',
          onSelected: (choice) async { await chooseCenter(choice.$1, choice.$2); redraw(); },
          itemBuilder: (_) => [
            for (final slot in ['Nhà', 'Nơi làm việc']) ...[
              PopupMenuItem(value: (slot, false), child: PassyText(slot)),
              PopupMenuItem(
                value: (slot, true),
                child: PassyText('Đặt lại vị trí $slot'),
              ),
            ],
          ],
          icon: const Icon(Icons.bookmark_border),
        ),
      if (browseCenter != null) ...[
        for (final km in [3, 10, 30])
          ChoiceChip(
            label: Text('$km km'),
            selected: browseRadius == km,
            onSelected: (_) { setState(() => browseRadius = km); redraw(); },
          ),
        TextButton(
          onPressed: () { setState(() => browseCenter = null); redraw(); },
          child: const PassyText('Xem theo khu vực'),
        ),
      ],
    ],
  );

  Widget districtDirectory() => sideCard('Khu vực Hà Nội', Column(
    children: [
      for (final group in districtWards.entries.take(showAllDistricts ? districtWards.length : 4))
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(left: 12),
          title: PassyText(group.key),
          children: [
            for (final ward in group.value)
              ListTile(
                dense: true,
                title: PassyText('Phường $ward'),
                selected: area == ward,
                onTap: () { setState(() { area = ward; browseCenter = null; wholeProvince = false; }); refresh(); },
              ),
          ],
        ),
      TextButton.icon(
        onPressed: () => setState(() => showAllDistricts = !showAllDistricts),
        icon: Icon(showAllDistricts ? Icons.expand_less : Icons.expand_more),
        label: PassyText(showAllDistricts ? 'Thu gọn' : 'Xem thêm quận'),
      ),
      TextButton(onPressed: pickArea, child: const PassyText('Tất cả phường, xã')),
    ],
  ));
}
