part of 'cloud_app.dart';

bool get isStagingBuild => stagingBuild ||
    (kIsWeb && passyBasePath(Uri.base) == '/test/');

// Keep the original listings columns intact for editing and for the official app.
Future<void> _loadStagePins(List<Map<String, dynamic>> rows) async {
  if (rows.every((row) => row['_stagePin'] != null)) return;
  try {
    final pins = await db.rpc(
      'stage_map_pins',
      params: {'ids': rows.map((row) => row['id']).toSet().toList()},
    ) as List;
    final byId = {for (final pin in pins) pin['id']: pin};
    for (final row in rows) {
      final pin = byId[row['id']];
      if (pin != null) row['_stagePin'] = pin;
    }
  } catch (error, stack) {
    reportPassyError(error, stack, 'location_trial:19');
    // A temporary outage leaves the existing public grid usable.
  }
}

LatLng? stageListingPin(Map row) {
  final pin = row['_stagePin'];
  return pin == null
      ? listingPin(row)
      : LatLng((pin['lat'] as num).toDouble(), (pin['lng'] as num).toDouble());
}

Future<void> saveStagePlace(
  BuildContext context,
  String id,
  LatLng point,
  bool exact,
) async {
  try {
    await db.rpc(
      'stage_set_place',
      params: {
        'target': id,
        'latitude': point.latitude,
        'longitude': point.longitude,
        'is_public': exact,
      },
    );
  } catch (failure, trace) { reportPassyError(failure, trace, 'location_trial:48');
    // The listing and its images are already committed. Never delete those files on a sidecar failure.
    if (context.mounted) {
      notice(
        context,
        'Tin đã lưu nhưng chưa cập nhật được ghim bản đồ. Hãy chọn lại vị trí trong Sửa tin.',
      );
    }
  }
}

Map<LatLng, List<int>> trialClusters(
  List<LatLng> points,
  Offset Function(LatLng) project,
) {
  final result = <LatLng, List<int>>{};
  for (final (i, point) in points.indexed) {
    final pixel = project(point);
    final anchor = result.keys
        .where((key) => (project(key) - pixel).distance < 54)
        .firstOrNull;
    result.putIfAbsent(anchor ?? point, () => []).add(i);
  }
  return result;
}

Widget _stageMarkers(
  _ListingPinGroups groups,
  ValueChanged<List<Map<String, dynamic>>>? open,
) => Builder(
  builder: (context) {
    final camera = MapCamera.of(context);
    final clusters = trialClusters(groups.keys.toList(), camera.projectAtZoom);
    final items = groups.values.toList();
    return MarkerLayer(
      markers: [
        for (final cluster in clusters.entries)
          _stageMarker(cluster.key, [
            for (final i in cluster.value) ...items[i],
          ], open),
      ],
    );
  },
);

Marker _stageMarker(
  LatLng point,
  List<Map<String, dynamic>> items,
  ValueChanged<List<Map<String, dynamic>>>? open,
) => Marker(
  point: point,
  width: 52,
  height: 52,
  child: GestureDetector(
    onTap: open == null ? null : () => open(items),
    child: Center(
      child: Badge.count(
        count: items.length,
        isLabelVisible: items.length > 1,
        backgroundColor: const Color(0xffb63f16),
        child: CircleAvatar(
          backgroundColor: Colors.white,
          radius: 22,
          child: ClipOval(
            child: ListingImage(
              path: items.first['image_path'] ?? '',
              size: 40,
              feedCover: true,
            ),
          ),
        ),
      ),
    ),
  ),
);
