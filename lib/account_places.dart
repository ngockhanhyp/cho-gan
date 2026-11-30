part of 'cloud_app.dart';

typedef AccountPlace = ({String area, LatLng point});

AccountPlace? readAccountPlace(User? user, String slot) =>
    decodeAccountPlace(user?.userMetadata?['passy_place_$slot']);

AccountPlace? decodeAccountPlace(dynamic data) {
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
        content: Text(displayMarketArea(guess)),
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

typedef SavedPlace = ({String id, String label, AccountPlace location});

List<SavedPlace> savedAccountPlaces(User? user) {
  final records = user?.userMetadata?['passy_places'];
  if (records is List) {
    return [
      for (final row in records)
        if (row is Map && row['id'] is String && row['label'] is String)
          if (decodeAccountPlace(row['place']) case final place?)
            (id: row['id'] as String, label: row['label'] as String, location: place),
    ];
  }
  return [
    for (final entry in const {'home': 'Nhà', 'work': 'Cơ quan'}.entries)
      if (readAccountPlace(user, entry.key) case final place?)
        (id: entry.key, label: entry.value, location: place),
  ];
}

SavedPlace? defaultAccountPlace(User? user) {
  final places = savedAccountPlaces(user);
  final id = user?.userMetadata?['passy_default_place'] ??
      (user?.userMetadata?['passy_places'] is List ? null : 'home');
  return places.where((place) => place.id == id).firstOrNull;
}

String? avatarPath(User? user) {
  final path = user?.userMetadata?['passy_avatar_path'];
  return path is String && path.startsWith('${user!.id}/avatar-') ? path : null;
}

class AddressLabelDialog extends StatefulWidget {
  const AddressLabelDialog({super.key, required this.initial});
  final String initial;
  @override
  State<AddressLabelDialog> createState() => _AddressLabelDialogState();
}

class _AddressLabelDialogState extends State<AddressLabelDialog> {
  late final label = TextEditingController(text: widget.initial);
  @override
  void dispose() { label.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Tên gợi nhớ'),
    content: TextField(controller: label, autofocus: true, maxLength: 60,
      decoration: const InputDecoration(hintText: 'Ví dụ: Nhà, Công ty, Kho hàng')),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
      FilledButton(onPressed: () {
        if (label.text.trim().isNotEmpty) Navigator.pop(context, label.text.trim());
      }, child: const Text('Chọn trên bản đồ')),
    ],
  );
}

Future<SavedPlace?> pickListingPlace(
  BuildContext context, {required String currentArea, LatLng? initial}
) async {
  final places = savedAccountPlaces(db.auth.currentUser);
  final defaultId = defaultAccountPlace(db.auth.currentUser)?.id;
  final choice = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .65),
      child: ListView(shrinkWrap: true, children: [
        if (places.isNotEmpty) const ListTile(title: Text('Địa chỉ đã lưu')),
        for (final (index, place) in places.indexed)
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text(place.label),
            subtitle: Text(displayMarketArea(place.location.area)),
            trailing: place.id == defaultId ? const Text('Mặc định') : null,
            onTap: () => Navigator.pop(sheet, index),
          ),
        ListTile(
          leading: const Icon(Icons.add_location_alt_outlined),
          title: const Text('Chọn địa điểm khác trên bản đồ'),
          onTap: () => Navigator.pop(sheet, -1),
        ),
      ]),
    )),
  );
  if (choice == null || !context.mounted) return null;
  if (choice >= 0) return places[choice];
  final point = await selectAccountPlace(context, title: 'Chọn địa điểm giao dịch',
    currentArea: currentArea, initial: initial);
  return point == null ? null : (id: '', label: 'Địa điểm khác', location: point);
}
