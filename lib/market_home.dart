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

extension MarketHome on _Home {
  Widget marketResults(List<Map<String,dynamic>> rows, bool wide) {
    final center = browseCenter;
    if (center == null) return listingSection(rows, wide);
    return _NearbyResults(center: center, radius: browseRadius, category: category,
      search: search, mode: transactionFilter, refreshVersion: refreshVersion,
      list: (items) => listingSection(items, wide), onMove: (p) => setState(() => browseCenter = p));
  }

  Future<void> chooseCenter([String? slot, bool replace = false]) async {
    final account = db.auth.currentUser?.id;
    final prefs = await SharedPreferences.getInstance();
    final key = 'passy.center.$account.$slot';
    if (!mounted || account != db.auth.currentUser?.id) return;
    final stored = slot == null || account == null ? null : prefs.getStringList(key);
    final saved = stored != null && stored.length == 2 ? LatLng(double.parse(stored.first),double.parse(stored.last)) : null;
    final point = saved != null && !replace ? saved : await chooseMarketPoint(context,
      initial: saved ?? browseCenter, title: slot == null ? 'Chọn tâm tìm kiếm' : 'Chọn vị trí · $slot');
    if (!mounted || point == null || account != db.auth.currentUser?.id) return;
    final rounded = listingPin(publicPin(point))!;
    if (slot != null && account != null) {
      await prefs.setStringList(key, [rounded.latitude.toString(), rounded.longitude.toString()]);
    }
    if (mounted) setState(() => browseCenter = rounded);
  }

  Widget nearbyMap() => Card(child: Padding(padding: const EdgeInsets.all(12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FilledButton.icon(onPressed: () => chooseCenter(), icon: const Icon(Icons.near_me),
        label: Text(browseCenter == null ? 'Tìm món quanh một địa điểm' : 'Đổi tâm tìm kiếm')),
      if (db.auth.currentUser != null)
        for (final slot in ['Nhà','Nơi làm việc'])
          Row(children: [Expanded(child: TextButton(onPressed: () => chooseCenter(slot), child: Text(slot))),
            IconButton(tooltip: 'Đặt lại vị trí $slot', icon: const Icon(Icons.edit_location_alt_outlined),
              onPressed: () => chooseCenter(slot,true))]),
      if (browseCenter != null) ...[
        Wrap(spacing: 4, children: [for (final km in [3,10,30]) ChoiceChip(label: Text('$km km'),
          selected: browseRadius == km, onSelected: (_) => setState(() => browseRadius = km))]),
        TextButton(onPressed: () => setState(() => browseCenter = null), child: Text('Xem theo khu vực · $area')),
      ],
    ])));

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
