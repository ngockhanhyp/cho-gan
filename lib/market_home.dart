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
    final rows = source.where((row) =>
        (!availableOnly || row['status'] == 'available') &&
        (!passyHandledOnly || row['handled_by_passy'] == true)).toList();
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
        (marketSort != 'default' ? 1 : 0) + (availableOnly ? 1 : 0) +
        (passyHandledOnly ? 1 : 0) + (area != nationwideMarket || browseCenter != null ? 1 : 0);
    return Material(
      color: Colors.white,
      elevation: pinned ? 2 : 0,
      surfaceTintColor: Colors.transparent,
      child: SizedBox(height: 54, child: Row(children: [
        Expanded(child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {
            ...ScrollConfiguration.of(context).dragDevices,
            PointerDeviceKind.mouse,
          }),
          child: ListView(scrollDirection: Axis.horizontal,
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
        ))),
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
    var onlyPassyHandled = passyHandledOnly;
    var selectedArea = area;
    var selectedPoint = browseCenter;
    var selectedRadius = browseRadius;
    var locationChanged = false;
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
                const Text('Khu vực và vị trí', style: TextStyle(fontWeight: FontWeight.w700)),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(selectedPoint == null ? Icons.place_outlined : Icons.my_location),
                  title: Text(displayMarketArea(selectedArea)),
                  subtitle: Text(selectedPoint == null ? 'Tìm khu vực hoặc dùng vị trí hiện tại' : 'Tìm quanh vị trí đã chọn'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final selection = await pickMarketMapLocation(context);
                    if (selection == null || !context.mounted) return;
                    update(() {
                      selectedArea = selection.area ?? 'Vị trí hiện tại';
                      selectedPoint = selection.point;
                      locationChanged = true;
                    });
                  },
                ),
                if (selectedPoint != null)
                  Wrap(spacing: 8, children: [
                    for (final radius in [3, 10, 30])
                      ChoiceChip(label: Text('$radius km'), selected: selectedRadius == radius,
                        onSelected: (_) => update(() => selectedRadius = radius)),
                  ]),
                const SizedBox(height: 12),
                const Text('Loại giao dịch', style: TextStyle(fontWeight: FontWeight.w700)),
                Wrap(spacing: 8, children: [
                  for (final item in ['Tất cả', 'Bán', 'Cho tặng'])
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
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: passyHandledMark(),
                  title: const Text('Chỉ xem tin do Passy xử lý'),
                  value: onlyPassyHandled,
                  onChanged: (value) => update(() => onlyPassyHandled = value),
                ),
              ]),
            )),
            const Divider(height: 1),
            Padding(padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Row(children: [
                TextButton(onPressed: () => update(() {
                  selectedMode = 'Tất cả';
                  selectedSort = 'default';
                  onlyAvailable = false;
                  onlyPassyHandled = false;
                  selectedArea = nationwideMarket;
                  selectedPoint = null;
                  selectedRadius = 3;
                  locationChanged = true;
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
      passyHandledOnly = onlyPassyHandled;
      browseRadius = selectedRadius;
    });
    if (locationChanged) await applyMarketLocation(selectedArea, selectedPoint);
  }

  Widget marketResults(List<Map<String,dynamic>> rows, bool wide) {
    final center = browseCenter;
    if (center == null) return listingSection(rows, wide);
    return _NearbyResults(center: center, radius: browseRadius, category: category,
      search: search, mode: transactionFilter, refreshVersion: refreshVersion,
      refine: refineMarketRows, list: (items) => listingSection(items, wide), onMove: (p) => setState(() => browseCenter = p));
  }

  Widget nearbyMap(List<Map<String, dynamic>> visibleListings, {required bool wide, bool full = false}) {
    final initialMapCenter = firstVisitPosition ?? defaultAccountPlace(db.auth.currentUser)?.location.point;
    final useInitialPosition = !full && browseCenter == null && area == nationwideMarket;
    final mapRows = useInitialPosition && initialMapCenter != null && nearbyPreviewRows != null
        ? visibleMarketRows(source: nearbyPreviewRows)
        : visibleListings;
    final publicListings = mapRows.where(
      (row) => row['status'] == 'available',
    );
    final areaCenter = nearbyCenters[marketDistrict(area)];
    final allPins = _groupListingPins(publicListings);
    final center =
        browseCenter ??
        (area == nationwideMarket ? initialMapCenter : null) ??
        marketAreaPoint ??
        areaCenter ??
        (allPins.isEmpty
            ? const LatLng(21.0285, 105.8542)
            : allPins.keys.first);
    final radius = browseCenter == null ? 10 : browseRadius;
    final distance = const Distance();
    final selectedArea = browseCenter == null && area != nationwideMarket;
    final groups = _ListingPinGroups.fromEntries(
      allPins.entries
          .where(
            (entry) =>
                selectedArea || distance.as(LengthUnit.Kilometer, center, entry.key) <= radius,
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

    Widget mapView(bool preview) {
      final pins = preview ? previewGroups : groups;
      final fit = (preview || selectedArea) && pins.isNotEmpty;
      final mapCenter = fit ? pins.keys.first : center;
      final mapZoom = fit && pins.length == 1 ? 14.0 : zoom;
      return interactiveMapEnabled
        ? GoogleListingsMap(
            key: ValueKey((mapCenter, mapZoom, preview ? previewPoints : points, fit)),
            lat: mapCenter.latitude,
            lng: mapCenter.longitude,
            zoom: mapZoom,
            fitPins: fit,
            points: preview ? previewPoints : points,
            onGroup: openGroup,
            onMove: (_, _) {},
            preview: preview,
          )
        : FlutterMap(
            key: ValueKey((mapCenter, mapZoom, preview ? previewPoints : points, fit)),
            options: MapOptions(
              initialCenter: mapCenter,
              initialZoom: mapZoom,
              initialCameraFit: fit && pins.length > 1
                  ? CameraFit.coordinates(coordinates: pins.keys.toList(),
                      padding: EdgeInsets.fromLTRB(28, 28, 28, preview ? 72 : 28),
                      maxZoom: 14)
                  : null,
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
              const Align(
                alignment: Alignment.bottomRight,
                child: ColoredBox(
                  color: Colors.white,
                  child: Padding(
                    padding: EdgeInsets.all(3),
                    child: Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 10)),
                  ),
                ),
              ),
            ],
          );
    }

    if (full) return mapView(false);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(height: wide ? 178 : 165,
        child: Stack(fit: StackFit.expand, children: [
          IgnorePointer(child: mapView(true)),
          if (selectedArea && previewGroups.isEmpty)
            const Align(alignment: Alignment.topCenter, child: Padding(
              padding: EdgeInsets.all(8),
              child: Chip(label: Text('Chưa có tin được ghim trong khu vực')),
            )),
          Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 7),
              child: TextButton.icon(
                onPressed: () => openMapMenu(wide),
                style: TextButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black87,
                  minimumSize: const Size(0, 29),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                icon: const Icon(Icons.place_outlined, size: 14, color: brand),
                label: Text('${displayMarketArea(marketMapLabel, short: true)} ▾',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  String get marketMapLabel => browseCenter != null || area != nationwideMarket
      ? area
      : firstVisitPosition != null
          ? firstVisitArea ?? 'Vị trí hiện tại'
          : defaultAccountPlace(db.auth.currentUser)?.location.area ?? nationwideMarket;

  Widget marketplaceMapTab(bool wide) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: OutlinedButton.icon(
            onPressed: () => openMapMenu(wide, showFullShortcut: false),
            icon: const Icon(Icons.place_outlined, size: 18),
            label: Text('${displayMarketArea(marketMapLabel, short: true)} ▾'),
          ),
        ),
      ),
      Expanded(child: nearbyMap(
        visibleMarketRows(acrossAreas: browseCenter != null), wide: wide, full: true)),
    ],
  );

  Future<({String? area, LatLng? point, bool full})?> pickMarketMapLocation(
    BuildContext caller, {bool showFullShortcut = false}
  ) {
    var query = '';
    var locating = false;
    return showModalBottomSheet<({String? area, LatLng? point, bool full})>(
      context: caller, isScrollControlled: true, showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (sheet) => StatefulBuilder(builder: (context, update) => SafeArea(
        child: SizedBox(height: MediaQuery.sizeOf(context).height * .54,
          child: Column(children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Tìm theo tên khu vực'),
                onChanged: (value) => update(() => query = value),
              )),
            ListTile(leading: const Icon(Icons.my_location), title: Text(locating ? 'Đang lấy vị trí…' : 'Dùng vị trí hiện tại'),
              onTap: locating ? null : () async {
                update(() => locating = true);
                try {
                  if (!kIsWeb && await Geolocator.checkPermission() == LocationPermission.denied) {
                    await Geolocator.requestPermission();
                  }
                  final fix = await Geolocator.getCurrentPosition(
                    locationSettings: const LocationSettings(timeLimit: Duration(seconds: 18)));
                  final point = LatLng(fix.latitude, fix.longitude);
                  final matched = await suggestedMarketArea(point.latitude, point.longitude);
                  if (sheet.mounted) Navigator.pop(sheet, (area: matched, point: point, full: false));
                } catch (_) {
                  if (sheet.mounted) {
                    update(() => locating = false);
                    notice(sheet, 'Chưa lấy được vị trí. Bạn có thể tìm khu vực theo tên.');
                  }
                }
              }),
            Expanded(child: ListView(children: [
              if (query.trim().isEmpty) ...[
                ListTile(title: const Text('Toàn quốc'), onTap: () => Navigator.pop(sheet, (area: nationwideMarket, point: null, full: false))),
                for (final item in savedAccountPlaces(db.auth.currentUser))
                  ListTile(title: Text(item.label), subtitle: Text(displayMarketArea(item.location.area)),
                    onTap: () => Navigator.pop(sheet, (area: item.location.area, point: item.location.point, full: false))),
                if (showFullShortcut) ListTile(title: const Text('Mở bản đồ'), onTap: () => Navigator.pop(sheet, (area: null, point: null, full: true))),
              ] else for (final name in searchMarketAreaLabels(query))
                ListTile(title: Text(displayMarketArea(name)), onTap: () => Navigator.pop(sheet, (area: name, point: null, full: false))),
            ])),
          ]),
        ),
      )),
    );
  }

  Widget mobileMarketLocation() => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () => openMapMenu(false, showFullShortcut: false),
          icon: const Icon(Icons.place_outlined, size: 18),
          label: Text(
            displayMarketArea(marketMapLabel, short: true),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      const SizedBox(width: 8),
      TextButton.icon(
        onPressed: () => openFullMarketMap(false),
        icon: const Icon(Icons.map_outlined, size: 18),
        label: const PassyText('Bản đồ'),
      ),
    ],
  );

  Future<void> openFullMarketMap(bool wide) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Bản đồ')),
      body: nearbyMap(visibleMarketRows(acrossAreas: browseCenter != null), wide: wide, full: true),
    )),
  );

  Future<void> openMapMenu(bool wide, {bool showFullShortcut = true}) async {
    final result = await pickMarketMapLocation(context, showFullShortcut: showFullShortcut);
    if (!mounted || result == null) return;
    if (result.full) {
      await openFullMarketMap(wide);
      return;
    }
    await applyMarketLocation(
      result.area ?? (result.point == null ? nationwideMarket : 'Vị trí hiện tại'),
      result.point,
    );
  }

  Future<void> applyMarketLocation(String selectedArea, LatLng? point) async {
    setState(() {
      area = selectedArea;
      wholeProvince = false;
      marketAreaPoint = null;
      browseCenter = point == null ? null : listingPin(publicPin(point));
    });
    final areaLookup = point == null && selectedArea != nationwideMarket
        ? findMarketAreaCenter(selectedArea)
        : Future<(double, double)?>.value(null);
    await refresh();
    final coordinates = await areaLookup;
    if (mounted && area == selectedArea && coordinates != null && browseCenter == null) {
      setState(() => marketAreaPoint = LatLng(coordinates.$1, coordinates.$2));
    }
  }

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
                onTap: () { setState(() { area = ward; browseCenter = null; wholeProvince = false; marketAreaPoint = null; }); refresh(); },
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
