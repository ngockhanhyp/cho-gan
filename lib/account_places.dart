part of 'cloud_app.dart';

typedef AccountPlace = ({String area, LatLng point});

AccountPlace? readAccountPlace(User? user, String slot) {
  final data = user?.userMetadata?['passy_place_$slot'];
  if (data is! Map ||
      data['area'] is! String ||
      !isListingMarketArea(data['area'] as String))
    return null;
  final lat = data['lat'], lng = data['lng'];
  if (lat is! num ||
      lng is! num ||
      !lat.isFinite ||
      !lng.isFinite ||
      lat.abs() > 90 ||
      lng.abs() > 180)
    return null;
  return (
    area: data['area'] as String,
    point: LatLng(lat.toDouble(), lng.toDouble()),
  );
}

Map<String, dynamic>? encodeAccountPlace(AccountPlace? place) => place == null
    ? null
    : {
        'area': place.area,
        'lat': place.point.latitude,
        'lng': place.point.longitude,
      };

Future<AccountPlace?> selectAccountPlace(
  BuildContext context, {
  required String title,
  required String currentArea,
  LatLng? initial,
}) async {
  final point = await chooseMarketPoint(
    context,
    title: title,
    initial: initial,
  );
  if (point == null || !context.mounted) return null;
  final guess = await suggestedMarketArea(point.latitude, point.longitude);
  if (!context.mounted) return null;
  if (guess != null) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Xác nhận phường / xã'),
        content: Text(guess),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Chọn lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (!context.mounted || confirmed == null) return null;
    if (confirmed) return (area: guess, point: point);
  }
  final area = await showLocationPicker(
    context,
    currentArea: guess ?? currentArea,
    forListing: true,
    remember: false,
  );
  return area == null ? null : (area: area, point: point);
}
