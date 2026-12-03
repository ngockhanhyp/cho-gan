part of 'cloud_app.dart';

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

TileLayer marketTiles({bool preview = false}) => TileLayer(
  panBuffer: preview ? 0 : 1,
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

  Future<void> restoreMarketView() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && !marketViewChanged &&
          prefs.getBool(_Home.marketViewPreference) == true) {
        setState(() => marketListView = true);
      }
    } catch (_) {}
  }

  Future<void> setMarketView(bool list) async {
    marketViewChanged = true;
    if (list == marketListView) return;
    setState(() => marketListView = list);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_Home.marketViewPreference, marketListView);
    } catch (_) {}
  }

  Widget marketToolbar() {
    final active = (transactionFilter != 'Tất cả' ? 1 : 0) +
        (marketSort != 'default' ? 1 : 0) + (availableOnly ? 1 : 0) +
        (passyHandledOnly ? 1 : 0) + (area != nationwideMarket || browseCenter != null ? 1 : 0);
    return Material(
      color: Colors.white,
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
        IconButton(
          tooltip: active == 0 ? tr('Lọc') : tr('Lọc ($active)'),
          onPressed: openMarketFilters,
          icon: Badge(
            isLabelVisible: active > 0,
            label: Text('$active'),
            child: const Icon(Icons.tune),
          ),
        ),
        IconButton(
          tooltip: tr('Kiểu hiển thị'),
          onPressed: () => setMarketView(!marketListView),
          icon: Icon(marketListView ? Icons.grid_view : Icons.view_agenda_outlined),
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

  Widget marketResults(List<Map<String,dynamic>> rows, bool wide, double width) {
    final center = browseCenter;
    if (center == null) return listingSection(rows, wide, width);
    return _NearbyResults(center: center, radius: browseRadius, category: category,
      search: search, mode: transactionFilter, refreshVersion: refreshVersion,
      refine: refineMarketRows, list: (items) => listingSection(items, wide, width), onMove: (p) => setState(() => browseCenter = p));
  }

  Widget nearbyMap(List<Map<String, dynamic>> visibleListings, {
    required bool wide,
    bool full = false,
    LatLng? focus,
    ValueChanged<LatLng>? onMove,
  }) {
    final initialMapCenter = firstVisitPosition ?? defaultAccountPlace(db.auth.currentUser)?.location.point;
    final useInitialPosition = !full && browseCenter == null && area == nationwideMarket;
    final mapRows = useInitialPosition && initialMapCenter != null && nearbyPreviewRows != null
        ? visibleMarketRows(source: nearbyPreviewRows)
        : visibleListings;
    final publicListings = mapRows.where(
      (row) => row['status'] == 'available',
    );
    final areaCenter = nearbyCenters[area];
    final allPins = _groupListingPins(publicListings);
    final center =
        focus ?? browseCenter ??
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
                full || selectedArea || distance.as(LengthUnit.Kilometer, center, entry.key) <= radius,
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
    final previewPoints = _mapListingPoints(previewGroups, photos: false);
    void openGroup(int index) =>
        _openMapListings(context, groups.values.elementAt(index), openListing);

    Widget mapView(bool preview) {
      final pins = preview ? previewGroups : groups;
      final fit = preview && pins.isNotEmpty;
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
            onMove: (lat, lng) => onMove?.call(LatLng(lat, lng)),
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
              onPositionChanged: (camera, gesture) {
                if (gesture) onMove?.call(camera.center);
              },
              interactionOptions: InteractionOptions(
                flags: preview ? InteractiveFlag.none : InteractiveFlag.all,
              ),
            ),
            children: [
              marketTiles(preview: preview),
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
                          child: preview
                              ? Center(child: Icon(Icons.place, color: brand, size: 24))
                              : Padding(
                            padding: const EdgeInsets.all(2),
                            child: ClipOval(
                              child: ListingImage(
                                path: entry.value.first['image_path'] ?? '',
                                size: 40,
                                feedCover: true,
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
          Semantics(
            button: true,
            label: 'Mở bản đồ',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => openFullMarketMap(wide),
            ),
          ),
          Positioned(
            left: 8,
            bottom: 7,
            child: IconButton.filledTonal(
              tooltip: 'Mở bản đồ',
              onPressed: () => openFullMarketMap(wide),
              icon: const Icon(Icons.open_in_full, size: 16),
            ),
          ),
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
                onPressed: openMapMenu,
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

  Widget marketplaceMapTab(bool wide) {
    final rows = visibleMarketRows(acrossAreas: browseCenter != null);
    final center = browseCenter ?? marketAreaPoint ?? firstVisitPosition ??
        defaultAccountPlace(db.auth.currentUser)?.location.point ??
        nearbyCenters[area] ?? _groupListingPins(rows).keys.firstOrNull ??
        const LatLng(21.0285, 105.8542);
    return _MarketMapExplorer(
      initialCenter: center,
      initialRows: rows,
      initialTerm: search,
      initialArea: marketMapLabel,
      buildMap: (items, point, onMove) => nearbyMap(
        items, wide: wide, full: true, focus: point, onMove: onMove,
      ),
      openListing: openListing,
      pickLocation: pickMarketMapLocation,
    );
  }

  Future<({String? area, LatLng? point})?> pickMarketMapLocation(
    BuildContext caller,
  ) {
    var query = '';
    var locating = false;
    return showModalBottomSheet<({String? area, LatLng? point})>(
      context: caller, isScrollControlled: true, showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (sheet) => StatefulBuilder(builder: (context, update) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SizedBox(height: MediaQuery.sizeOf(context).height * .48,
          child: ListView(children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
              child: placeSearchEnabled
                  ? PlaceSearchBox(
                      hint: 'Tìm địa chỉ hoặc khu vực',
                      onQueryChanged: (value) => update(() => query = value),
                      onSelected: (lat, lng) => Navigator.pop(sheet,
                        (area: null, point: LatLng(lat, lng))),
                    )
                  : TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Tìm địa chỉ hoặc khu vực',
                      ),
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
                  if (sheet.mounted) Navigator.pop(sheet, (area: matched, point: point));
                } catch (_) {
                  if (sheet.mounted) {
                    update(() => locating = false);
                    notice(sheet, 'Chưa lấy được vị trí. Bạn có thể tìm khu vực theo tên.');
                  }
                }
              }),
              if (query.trim().isEmpty) ...[
                ListTile(title: const Text('Toàn quốc'), onTap: () => Navigator.pop(sheet, (area: nationwideMarket, point: null))),
                for (final item in savedAccountPlaces(db.auth.currentUser))
                  ListTile(title: Text(item.label), subtitle: Text(displayMarketArea(item.location.area)),
                    onTap: () => Navigator.pop(sheet, (area: item.location.area, point: item.location.point))),
              ] else for (final name in searchMarketAreaLabels(query))
                ListTile(title: Text(displayMarketArea(name)), onTap: () => Navigator.pop(sheet, (area: name, point: null))),
          ]),
        )),
      )),
    );
  }

  Future<void> openFullMarketMap(bool wide) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => Scaffold(
      appBar: AppBar(title: const PassyText('Bản đồ')),
      body: marketplaceMapTab(wide),
    )),
  );

  Future<void> openMapMenu() async {
    final result = await pickMarketMapLocation(context);
    if (!mounted || result == null) return;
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

}

class _MarketMapExplorer extends StatefulWidget {
  const _MarketMapExplorer({
    required this.initialCenter,
    required this.initialRows,
    required this.initialTerm,
    required this.initialArea,
    required this.buildMap,
    required this.pickLocation,
    required this.openListing,
  });

  final LatLng initialCenter;
  final List<Map<String, dynamic>> initialRows;
  final String initialTerm, initialArea;
  final Widget Function(List<Map<String, dynamic>>, LatLng, ValueChanged<LatLng>) buildMap;
  final Future<({String? area, LatLng? point})?> Function(BuildContext) pickLocation;
  final ValueChanged<Map<String, dynamic>> openListing;

  @override
  State<_MarketMapExplorer> createState() => _MarketMapExplorerState();
}

class _MarketMapExplorerState extends State<_MarketMapExplorer> {
  late final search = TextEditingController(text: widget.initialTerm);
  late LatLng center = widget.initialCenter;
  late String area = widget.initialArea;
  late List<Map<String, dynamic>> rows = widget.initialRows;
  LatLng? moved;
  bool searching = false;
  bool hasSearched = false;
  int radius = 10;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void mapMoved(LatLng point) {
    if (const Distance().as(LengthUnit.Kilometer, center, point) < .15) {
      if (moved != null) setState(() => moved = null);
      return;
    }
    if (moved == null) {
      setState(() => moved = point);
    } else {
      moved = point;
    }
  }

  Future<void> findInArea({LatLng? target}) async {
    if (searching) return;
    final point = target ?? moved ?? center;
    setState(() => searching = true);
    try {
      final data = await db.rpc('nearby_market_listings', params: {
        'lat': point.latitude,
        'lng': point.longitude,
        'km': radius,
        'term': search.text.trim(),
      });
      if (!mounted) return;
      setState(() {
        rows = List<Map<String, dynamic>>.from(data);
        center = point;
        moved = null;
        hasSearched = true;
      });
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Future<void> chooseArea() async {
    final selected = await widget.pickLocation(context);
    if (selected == null || !mounted) return;
    final label = selected.area ?? 'Vị trí hiện tại';
    if (label == nationwideMarket && selected.point == null) {
      setState(() {
        area = label;
        center = widget.initialCenter;
        rows = widget.initialRows;
        moved = null;
        hasSearched = false;
      });
      return;
    }
    final coordinates = selected.point == null
        ? await findMarketAreaCenter(label)
        : null;
    if (!mounted) return;
    final target = selected.point ?? (coordinates == null
        ? nearbyCenters[label]
        : LatLng(coordinates.$1, coordinates.$2));
    if (target == null) {
      notice(context, 'Chưa định vị được khu vực này trên bản đồ.');
      return;
    }
    await findInArea(target: target);
    if (mounted && center == target) setState(() => area = label);
  }

  @override
  Widget build(BuildContext context) {
    final controls = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          TextField(
            controller: search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => findInArea(),
            decoration: InputDecoration(
              hintText: 'Tìm món đồ quanh đây',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: 'Tìm món đồ',
                onPressed: searching ? null : () => findInArea(),
                icon: const Icon(Icons.arrow_forward),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: OutlinedButton.icon(
                onPressed: searching ? null : chooseArea,
                icon: const Icon(Icons.place_outlined, size: 17),
                label: Text(displayMarketArea(area), maxLines: 1, overflow: TextOverflow.ellipsis),
              )),
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: radius,
                onChanged: searching ? null : (value) {
                  if (value == null) return;
                  setState(() => radius = value);
                  findInArea();
                },
                items: [
                  for (final km in [3, 10, 30])
                    DropdownMenuItem(value: km, child: Text('$km km')),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    final results = ListView.builder(
      itemCount: rows.isEmpty ? 1 : rows.length,
      itemBuilder: (context, index) {
        if (rows.isEmpty) {
          return ListTile(title: PassyText(hasSearched
              ? 'Chưa có món nào trong khu vực này'
              : 'Kéo bản đồ để khám phá khu vực khác'));
        }
        final row = rows[index];
        return ListTile(
          leading: ListingImage(path: row['image_path'] ?? '', size: 46, feedCover: true),
          title: MarketplaceListingTitle(row, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(money(row['price'])),
          onTap: () => widget.openListing(row),
        );
      },
    );
    final map = Stack(
      fit: StackFit.expand,
      children: [
        widget.buildMap(rows, center, mapMoved),
        if (searching) const Align(alignment: Alignment.topCenter, child: LinearProgressIndicator()),
        if (moved != null && !searching)
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: Center(child: FilledButton.icon(
              onPressed: () => findInArea(),
              icon: const Icon(Icons.refresh),
              label: const PassyText('Tìm trong khu vực này'),
            )),
          ),
      ],
    );

    return SafeArea(child: LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= 780) {
        return Row(children: [
          SizedBox(width: 340, child: Column(children: [controls, Expanded(child: results)])),
          Expanded(child: map),
        ]);
      }
      return Column(children: [
        controls,
        Expanded(flex: 3, child: map),
        Expanded(child: results),
      ]);
    }));
  }
}
