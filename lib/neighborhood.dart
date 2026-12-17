part of 'cloud_app.dart';

LatLng? listingPin(Map row) {
  final lat = row['pickup_lat'], lng = row['pickup_lng'];
  return lat is num && lng is num
      ? LatLng(lat.toDouble(), lng.toDouble())
      : null;
}

typedef _ListingPinGroups = Map<LatLng, List<Map<String, dynamic>>>;

_ListingPinGroups _groupListingPins(Iterable<Map<String, dynamic>> rows) {
  final groups = <LatLng, List<Map<String, dynamic>>>{};
  for (final row in rows) {
    final pin = stageListingPin(row);
    if (pin != null) groups.putIfAbsent(pin, () => []).add(row);
  }
  return groups;
}

String _mapListingPoints(_ListingPinGroups groups) => jsonEncode([
  for (final entry in groups.entries)
    [
      entry.key.latitude,
      entry.key.longitude,
      entry.value.length,
      if (entry.value.first['image_path'] case final String path when path.isNotEmpty)
        _mapCoverUrl(path)
      else null,
      if (stageMap) true,
    ],
]);

String _mapCoverUrl(String path) {
  final name = _availableFeedThumbnails[path];
  if (name != null && RegExp(r'^[a-f0-9]{24}\.jpg$').hasMatch(name)) {
    return _feedThumbnailUrl(name).toString();
  }
  final cover = RegExp(r'-feed-v1\.(jpg|png|webp)$').hasMatch(path) ? '$path.feed.jpg' : path;
  return db.storage.from('listing-images').getPublicUrl(cover);
}

Future<void> _openMapListings(
  BuildContext context,
  List<Map<String, dynamic>> items,
  ValueChanged<Map<String, dynamic>> onOpen,
) async {
  if (items.length == 1) {
    onOpen(items.single);
    return;
  }
  final selected = await showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final row in items)
            ListTile(
              leading: ListingImage(path: row['image_path'] ?? '', size: 48),
              title: Text(row['title']),
              subtitle: Text(
                listingIsGift(row) ? 'Cho tặng' : money(row['price']),
              ),
              onTap: () => Navigator.pop(sheet, row),
            ),
        ],
      ),
    ),
  );
  if (selected != null && context.mounted) onOpen(selected);
}

Map<String, dynamic> publicPin(LatLng? point) => {
  'pickup_lat': point == null ? null : (point.latitude * 100).round() / 100,
  'pickup_lng': point == null ? null : (point.longitude * 100).round() / 100,
};

Future<LatLng?> chooseMarketPoint(
  BuildContext context, {
  LatLng? initial,
  required String title,
}) => Navigator.push<LatLng>(
  context,
  MaterialPageRoute(
    builder: (_) => _PointPicker(initial: initial, title: title),
  ),
);

class _PointPicker extends StatefulWidget {
  final LatLng? initial;
  final String title;
  const _PointPicker({required this.initial, required this.title});
  @override
  State<_PointPicker> createState() => _PointPickerState();
}

class _PointPickerState extends State<_PointPicker> {
  final controller = MapController();
  late LatLng? point = widget.initial;
  bool locating = false;
  bool fallbackReady = false;

  Future<void> gps() async {
    setState(() => locating = true);
    try {
      if (!kIsWeb &&
          await Geolocator.checkPermission() == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      final fix = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      final selected = LatLng(fix.latitude, fix.longitude);
      if (fallbackReady) controller.move(selected, 16);
      setState(() => point = selected);
    } catch (_) {
      if (mounted)
        notice(
          context,
          'Chưa lấy được vị trí. Bạn có thể tìm địa điểm hoặc đặt ghim trên bản đồ.',
        );
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Column(
      children: [
        if (placeSearchEnabled)
          PlaceSearchBox(
            onSelected: (lat, lng) {
              final selected = LatLng(lat, lng);

              if (fallbackReady) controller.move(selected, 16);
              setState(() => point = selected);
            },
          ),
        Expanded(
          child: InteractiveGooglePicker(
                  lat: point?.latitude ?? 16.05,
                  lng: point?.longitude ?? 108.2,
                  hasPoint: point != null,
                  onPoint: (lat, lng) =>
                      setState(() => point = LatLng(lat, lng)),
              fallback: FlutterMap(
                  mapController: controller,
                  options: MapOptions(
                    onMapReady: () => fallbackReady = true,
                    initialCenter: point ?? const LatLng(16.05, 108.2),
                    initialZoom: point == null ? 5 : 15,
                    onTap: (_, position) => setState(() => point = position),
                  ),
                  children: [
                    marketTiles(),
                    if (point != null)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: point!,
                            alignment: Alignment.topCenter,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: (event) {
                                final camera = controller.camera;
                                final next = camera.latLngToScreenOffset(point!) + event.delta;
                                setState(() => point = camera.screenOffsetToLatLng(next));
                              },
                              child: const Icon(Icons.location_on, size: 38, color: brand),
                            ),
                          ),
                        ],
                      ),
                    const SimpleAttributionWidget(
                      source: Text('OpenStreetMap contributors'),
                    ),
                  ],
                ),
            ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                const Text('Kéo ghim đến đúng chỗ, hoặc chạm vào điểm mới trên bản đồ.'),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: locating ? null : gps,
                      icon: const Icon(Icons.my_location),
                      label: Text(
                        locating ? 'Đang tìm vị trí…' : 'Vị trí hiện tại',
                      ),
                    ),
                    FilledButton(
                      onPressed: point == null
                          ? null
                          : () => Navigator.pop(context, point),
                      child: const Text('Dùng điểm này'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _NearbyResults extends StatefulWidget {
  final LatLng center;
  final int radius;
  final String category, search, mode;
  final int refreshVersion;
  final List<Map<String, dynamic>> Function(List<Map<String, dynamic>>) refine;
  final Widget Function(List<Map<String, dynamic>>) list;
  final ValueChanged<LatLng> onMove;
  const _NearbyResults({
    required this.center,
    required this.radius,
    required this.category,
    required this.search,
    required this.mode,
    required this.refreshVersion,
    required this.list,
    required this.refine,
    required this.onMove,
  });
  @override
  State<_NearbyResults> createState() => _NearbyResultsState();
}

class _NearbyResultsState extends State<_NearbyResults> {
  late Future<List<Map<String, dynamic>>> result = fetch();
  bool map = false;
  LatLng? moved;
  Future<List<Map<String, dynamic>>> fetch() async {
    final data = await db.rpc(
      'nearby_market_listings',
      params: {
        'lat': widget.center.latitude,
        'lng': widget.center.longitude,
        'km': widget.radius,
        'term': widget.search.trim(),
        'kind': widget.category == 'Tất cả' ? '' : widget.category,
        'sale_mode': widget.mode == 'Tất cả'
            ? ''
            : widget.mode == 'Cho tặng'
            ? 'gift'
            : 'sale',
      },
    );
    final rows = List<Map<String, dynamic>>.from(data);
    await _loadStagePins(rows);
    return rows;
  }

  @override
  void didUpdateWidget(covariant _NearbyResults old) {
    super.didUpdateWidget(old);
    if (widget.center != old.center ||
        widget.radius != old.radius ||
        widget.category != old.category ||
        widget.search != old.search ||
        widget.mode != old.mode ||
        widget.refreshVersion != old.refreshVersion) {
      result = fetch();
      moved = null;
    }
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
        future: result,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SliverToBoxAdapter(child: LinearProgressIndicator());
          }
          if (snapshot.hasError) {
            return SliverToBoxAdapter(child: TextButton(
              onPressed: () => setState(() => result = fetch()),
              child: const Text('Chưa tải được tin quanh đây · Thử lại'),
            ));
          }
          final rows = widget.refine(snapshot.requireData);
          final groups = _groupListingPins(rows);
          void openGroup(List<Map<String, dynamic>> items) =>
              showModalBottomSheet<void>(
                context: context,
                builder: (sheet) => SafeArea(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final row in items)
                        ListTile(
                          title: Text(row['title']),
                          subtitle: Text(money(row['price'])),
                          onTap: () {
                            Navigator.pop(sheet);
                            Navigator.push(
                              context,
                              _listingDetailRoute(row),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              );
          final points = _mapListingPoints(groups);
          return SliverMainAxisGroup(slivers: [
            SliverToBoxAdapter(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(() => map = !map),
                icon: Icon(map ? Icons.list : Icons.map_outlined),
                label: Text(map ? 'Ẩn bản đồ' : 'Xem bản đồ món đồ'),
              ),
              if (map) ...[
                SizedBox(
                  height: 340,
                  child: GoogleListingsMap(
                          key: ValueKey((widget.center, widget.radius, points)),
                          lat: widget.center.latitude,
                          lng: widget.center.longitude,
                          zoom: widget.radius == 3
                              ? 13
                              : widget.radius == 10
                              ? 11.5
                              : 10,
                          points: points,
                          onGroup: (ids) => openGroup([
                            for (final id in ids) ...groups.values.elementAt(id),
                          ]),
                          onMove: (lat, lng) => moved = LatLng(lat, lng),
                      fallback: FlutterMap(
                          key: ValueKey((widget.center, widget.radius)),
                          options: MapOptions(
                            initialCenter: widget.center,
                            initialZoom: widget.radius == 3
                                ? 13
                                : widget.radius == 10
                                ? 11.5
                                : 10,
                            onPositionChanged: (camera, gesture) {
                              if (gesture) moved = camera.center;
                            },
                          ),
                          children: [
                            marketTiles(),
                            if (stageMap) _stageMarkers(groups, openGroup)
                            else MarkerLayer(
                              markers: [
                                for (final entry in groups.entries)
                                  Marker(
                                    point: entry.key,
                                    width: 50,
                                    height: 46,
                                    child: IconButton.filled(
                                      tooltip: '${entry.value.length} món',
                                      icon: entry.value.length == 1
                                          ? const Icon(Icons.sell)
                                          : Text('${entry.value.length}'),
                                      onPressed: () => openGroup(entry.value),
                                    ),
                                  ),
                              ],
                            ),
                            const SimpleAttributionWidget(
                              source: Text('OpenStreetMap contributors'),
                            ),
                          ],
                        ),
                    ),
                ),
                TextButton(
                  onPressed: () => widget.onMove(moved ?? widget.center),
                  child: const Text('Tìm trong vùng này'),
                ),
              ],
              if (rows.isEmpty)
                const Text(
                  'Chưa có món được ghim trong bán kính này. Bạn có thể tăng bán kính hoặc xem tin theo khu vực.',
                ),
              ],
            )),
            widget.list(rows),
          ]);
        },
      );
}

Widget pinButton(
  BuildContext context,
  LatLng? pin,
  ValueChanged<LatLng?>? change,
) => Wrap(
  children: [
    TextButton.icon(
      onPressed: change == null
          ? null
          : () async {
              final next = await chooseMarketPoint(
                context,
                initial: pin,
                title: 'Ghim vị trí gần đúng của món đồ',
              );
              if (context.mounted && next != null) change(next);
            },
      icon: const Icon(Icons.add_location_alt_outlined),
      label: Text(
        pin == null
            ? 'Thêm ghim để xuất hiện khi tìm quanh đây'
            : 'Sửa ghim gần đúng',
      ),
    ),
    if (pin != null)
      IconButton(
        tooltip: 'Bỏ ghim',
        onPressed: change == null ? null : () => change(null),
        icon: const Icon(Icons.close),
      ),
  ],
);
