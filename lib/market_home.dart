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
    ValueChanged<MarketMapViewport>? onViewport,
    double? focusZoom,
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
          .take(stageMap && full ? allPins.length : 12),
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
      final fit = preview && pins.isNotEmpty;
      final mapCenter = fit ? pins.keys.first : center;
      final mapZoom = focusZoom ?? (fit && pins.length == 1 ? 14.0 : zoom);
      return GoogleListingsMap(
          key: ValueKey((mapCenter, mapZoom, preview ? previewPoints : points, fit)),
          lat: mapCenter.latitude,
          lng: mapCenter.longitude,
          zoom: mapZoom,
          fitPins: fit,
          points: preview ? previewPoints : points,
          onGroup: (ids) => _openMapListings(context, [
            for (final id in ids) ...pins.values.elementAt(id),
          ], openListing),
          onMove: (_, _) {},
          onViewport: onViewport,
          preview: preview,
          fallback: FlutterMap(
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
                final bounds = camera.visibleBounds;
                if (onViewport == null) return;
                final viewport = (
                  lat: camera.center.latitude, lng: camera.center.longitude,
                  south: bounds.south, west: bounds.west,
                  north: bounds.north, east: bounds.east, zoom: camera.zoom,
                );
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) onViewport(viewport);
                });
              },
              interactionOptions: InteractionOptions(
                flags: preview ? InteractiveFlag.none : InteractiveFlag.all,
              ),
            ),
            children: [
              marketTiles(preview: preview),
              if (stageMap)
                _stageMarkers(pins, preview ? null : (items) => _openMapListings(context, items, openListing))
              else MarkerLayer(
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
          ),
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
      buildMap: (items, point, zoom, onViewport) => nearbyMap(
        items, wide: wide, full: true, focus: point, focusZoom: zoom, onViewport: onViewport,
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
                      onSelected: (_, _) {},
                      onAddressSelected: (label, lat, lng) => Navigator.pop(sheet,
                        (area: label, point: LatLng(lat, lng))),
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
                const ListTile(title: PassyText('Khu vực gợi ý'), dense: true),
                for (final suggestion in const ['Cầu Giấy', 'Ba Đình', 'Hoàn Kiếm', 'Tây Hồ'])
                  ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: Text(displayMarketArea(suggestion)),
                    onTap: () => Navigator.pop(sheet, (area: suggestion, point: null)),
                  ),
                ListTile(title: const Text('Toàn quốc'), onTap: () => Navigator.pop(sheet, (area: nationwideMarket, point: null))),
                for (final item in savedAccountPlaces(db.auth.currentUser))
                  ListTile(title: Text(item.label), subtitle: Text(displayMarketArea(item.location.area)),
                    onTap: () => Navigator.pop(sheet, (area: item.location.area, point: item.location.point))),
              ] else for (final name in searchMarketAreaLabels(query))
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(displayMarketArea(name)),
                  onTap: () => Navigator.pop(sheet, (area: name, point: null)),
                ),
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
      browseCenter = point == null ? null : stageMap ? point : listingPin(publicPin(point));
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
  final Widget Function(List<Map<String, dynamic>>, LatLng, double, ValueChanged<MarketMapViewport>) buildMap;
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
  MarketMapViewport? viewport;
  double zoom = 11.5;
  bool moved = false;
  bool searching = false;
  bool locating = false;
  bool hasSearched = false;
  String? pendingArea;
  List<String> areaSuggestions = [];

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void updateViewport(MarketMapViewport next) {
    viewport = next;
    final changed = const Distance().as(
      LengthUnit.Kilometer, center, LatLng(next.lat, next.lng),
    ) >= .15 || (next.zoom - zoom).abs() > .1;
    if (changed) pendingArea = null;
    final needsSearch = changed || pendingArea != null;
    if (needsSearch != moved) setState(() => moved = needsSearch);
  }

  Future<void> findInArea() async {
    final bounds = viewport;
    if (searching || bounds == null) return;
    final point = LatLng(bounds.lat, bounds.lng);
    final term = search.text.trim();
    setState(() {
      searching = true;
      areaSuggestions = [];
    });
    try {
      final pad = stageMap ? .009 : 0;
      var query = db.from('listings').select()
          .eq('status', 'available').eq('moderated', false)
          .gte('pickup_lat', bounds.south-pad).lte('pickup_lat', bounds.north+pad);
      final west = ((bounds.west - pad + 180) % 360) - 180;
      final east = ((bounds.east + pad + 180) % 360) - 180;
      if ((bounds.east - bounds.west).abs() < 360) {
        query = west <= east
            ? query.gte('pickup_lng', west).lte('pickup_lng', east)
            : query.or('pickup_lng.gte.$west,pickup_lng.lte.$east');
      }
      if (term.isNotEmpty) query = query.ilike('title', '%$term%');
      final data = await query.order('created_at', ascending: false).limit(200);
      await _loadStagePins(data);
      if (stageMap) { data.removeWhere((row) {
        final point = stageListingPin(row);
        return point == null || point.latitude < bounds.south || point.latitude > bounds.north ||
          point.longitude < bounds.west || point.longitude > bounds.east;
      }); }
      if (!mounted) return;
      final selectedName = pendingArea;
      setState(() {
        rows = data;
        center = point;
        zoom = bounds.zoom;
        moved = false;
        hasSearched = true;
        pendingArea = null;
        area = selectedName ?? 'Khu vực trên bản đồ';
      });
      if (selectedName == null) {
        final name = await suggestedMarketArea(point.latitude, point.longitude);
        if (mounted && center == point && name != null) setState(() => area = name);
      }
    } catch (error) {
      if (mounted) notice(context, friendly(error));
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  void moveTo(LatLng target, String label) {
    setState(() {
      area = label;
      pendingArea = label;
      viewport = null;
      center = target;
      zoom = 13;
      moved = true;
    });
  }

  Future<void> locate() async {
    if (locating || searching) return;
    setState(() => locating = true);
    try {
      if (!kIsWeb && await Geolocator.checkPermission() == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      final fix = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 18)),
      );
      if (!mounted) return;
      moveTo(LatLng(fix.latitude, fix.longitude), 'Vị trí hiện tại');
    } catch (_) {
      if (mounted) notice(context, 'Chưa lấy được vị trí hiện tại.');
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  Future<void> chooseArea() async {
    final selected = await widget.pickLocation(context);
    if (selected == null || !mounted) return;
    final label = selected.area ?? 'Địa chỉ đã chọn';
    if (label == nationwideMarket && selected.point == null) {
      setState(() {
        area = label;
        center = widget.initialCenter;
        zoom = 11.5;
        rows = widget.initialRows;
        moved = false;
        pendingArea = null;
        hasSearched = false;
      });
      return;
    }
    final coordinates = selected.point == null ? await findMarketAreaCenter(label) : null;
    if (!mounted) return;
    final target = selected.point ?? (coordinates == null
        ? nearbyCenters[label]
        : LatLng(coordinates.$1, coordinates.$2));
    if (target == null) {
      notice(context, 'Chưa định vị được khu vực này trên bản đồ.');
      return;
    }
    moveTo(target, label);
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
            onChanged: (value) => setState(() {
              areaSuggestions = searchMarketAreaLabels(value, limit: 4);
            }),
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
          if (areaSuggestions.isNotEmpty)
            SizedBox(
              height: 74,
              child: ListView.builder(
                itemCount: areaSuggestions.length,
                itemBuilder: (_, index) {
                  final name = areaSuggestions[index];
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.place_outlined, size: 17),
                    title: Text(displayMarketArea(name)),
                    onTap: () async {
                      search.clear();
                      setState(() => areaSuggestions = []);
                      final coordinates = await findMarketAreaCenter(name);
                      if (!mounted) return;
                      final point = coordinates == null
                          ? nearbyCenters[name]
                          : LatLng(coordinates.$1, coordinates.$2);
                      if (point == null) {
                        notice(context, 'Chưa định vị được khu vực này trên bản đồ.');
                      } else {
                        moveTo(point, name);
                      }
                    },
                  );
                },
              ),
            ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: searching ? null : chooseArea,
            icon: const Icon(Icons.place_outlined, size: 17),
            label: Text(displayMarketArea(area), maxLines: 1, overflow: TextOverflow.ellipsis),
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
        widget.buildMap(rows, center, zoom, updateViewport),
        if (stageMap)
          Positioned(left: 8, bottom: 26, child: IgnorePointer(child: Material(
            color: Colors.white, borderRadius: BorderRadius.circular(12),
            child: Padding(padding: const EdgeInsets.all(7), child: Text(
              rows.any((r) => r['_stagePin']?['kind'] == 'legacy')
                ? 'Tin cũ dùng vị trí ước tính' : 'Bản đồ thử nghiệm',
              style: const TextStyle(fontSize: 11))),
          ))),
        if (searching) const Align(alignment: Alignment.topCenter, child: LinearProgressIndicator()),
        if (moved && !searching)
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
        Positioned(
          right: 14,
          bottom: 24,
          child: IconButton.filledTonal(
            tooltip: 'Vị trí hiện tại của tôi',
            onPressed: locating ? null : locate,
            icon: locating
                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location),
          ),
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
