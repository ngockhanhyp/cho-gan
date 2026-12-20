import 'package:http/http.dart' as http;
import 'dart:convert';
import 'google_map_stub.dart' if (dart.library.js_interop) 'google_map_web.dart';
import 'i18n.dart';
import 'vietnam_areas.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'error_report.dart';
import 'device_location.dart';

/// Current Hanoi units (2025 administrative arrangement): 51 wards and 75 communes.
/// Kept as plain labels so existing listing.area text remains searchable.
const hanoiWards = <String>[
  'Ba Đình',
  'Ngọc Hà',
  'Giảng Võ',
  'Hoàn Kiếm',
  'Cửa Nam',
  'Phú Thượng',
  'Hồng Hà',
  'Tây Hồ',
  'Bồ Đề',
  'Việt Hưng',
  'Phúc Lợi',
  'Long Biên',
  'Nghĩa Đô',
  'Cầu Giấy',
  'Yên Hòa',
  'Ô Chợ Dừa',
  'Láng',
  'Văn Miếu - Quốc Tử Giám',
  'Kim Liên',
  'Đống Đa',
  'Hai Bà Trưng',
  'Vĩnh Tuy',
  'Bạch Mai',
  'Vĩnh Hưng',
  'Định Công',
  'Tương Mai',
  'Lĩnh Nam',
  'Hoàng Mai',
  'Hoàng Liệt',
  'Yên Sở',
  'Phương Liệt',
  'Khương Đình',
  'Thanh Xuân',
  'Từ Liêm',
  'Thượng Cát',
  'Đông Ngạc',
  'Xuân Đỉnh',
  'Tây Tựu',
  'Phú Diễn',
  'Xuân Phương',
  'Tây Mỗ',
  'Đại Mỗ',
  'Thanh Liệt',
  'Kiến Hưng',
  'Hà Đông',
  'Yên Nghĩa',
  'Phú Lương',
  'Sơn Tây',
  'Tùng Thiện',
  'Dương Nội',
  'Chương Mỹ',
];

const hanoiCommunes = <String>[
  'Sóc Sơn',
  'Kim Anh',
  'Trung Giã',
  'Đa Phúc',
  'Nội Bài',
  'Đông Anh',
  'Phúc Thịnh',
  'Thư Lâm',
  'Thiên Lộc',
  'Vĩnh Thanh',
  'Phù Đổng',
  'Thuận An',
  'Gia Lâm',
  'Bát Tràng',
  'Thanh Trì',
  'Đại Thanh',
  'Ngọc Hồi',
  'Nam Phù',
  'Yên Xuân',
  'Quang Minh',
  'Yên Lãng',
  'Tiến Thắng',
  'Mê Linh',
  'Đoài Phương',
  'Quảng Oai',
  'Cổ Đô',
  'Minh Châu',
  'Vật Lại',
  'Bất Bạt',
  'Suối Hai',
  'Ba Vì',
  'Yên Bài',
  'Phúc Thọ',
  'Phúc Lộc',
  'Hát Môn',
  'Đan Phượng',
  'Liên Minh',
  'Ô Diên',
  'Hoài Đức',
  'Dương Hòa',
  'Sơn Đồng',
  'An Khánh',
  'Quốc Oai',
  'Kiều Phú',
  'Hưng Đạo',
  'Phú Cát',
  'Thạch Thất',
  'Hạ Bằng',
  'Hòa Lạc',
  'Tây Phương',
  'Phú Nghĩa',
  'Xuân Mai',
  'Quảng Bị',
  'Trần Phú',
  'Hòa Phú',
  'Thanh Oai',
  'Bình Minh',
  'Tam Hưng',
  'Dân Hòa',
  'Thường Tín',
  'Hồng Vân',
  'Thượng Phúc',
  'Chương Dương',
  'Phú Xuyên',
  'Phượng Dực',
  'Chuyên Mỹ',
  'Đại Xuyên',
  'Vân Đình',
  'Ứng Thiên',
  'Ứng Hòa',
  'Hòa Xá',
  'Mỹ Đức',
  'Phúc Sơn',
  'Hồng Sơn',
  'Hương Sơn',
];

/// Legacy labels remain available for records created before ward-level areas.
/// They must not be treated as a current ward or converted to one automatically.
const legacyPassyAreas = ['Nam Từ Liêm'];

const passyAreas = [
  ...hanoiWards,
  ...hanoiCommunes,
  ...legacyPassyAreas,
  'Tất cả Hà Nội',
];

const nationwideMarket = 'Toàn quốc';
const hanoiMarket = 'Tất cả Hà Nội';
const hanoiProvince = 'Thành phố Hà Nội';

String officialMarketArea(String province, String ward) {
  final short = ward.replaceFirst(RegExp(r'^(Phường|Xã|Đặc khu) '), '');
  return province == hanoiProvince && passyAreas.contains(short) ? short : '$ward · $province';
}

final marketAreasByProvince = {
  for (final entry in vietnamAreas.entries)
    entry.key: [for (final ward in entry.value.values) officialMarketArea(entry.key, ward)],
};

final _marketProvinceByArea = {
  for (final entry in marketAreasByProvince.entries)
    for (final area in entry.value) area: entry.key,
  for (final area in passyAreas) area: hanoiProvince,
};

String _searchKey(String input) {
  var value=input.trim().toLowerCase();
  for(final pair in const {'a':'àáạảãâầấậẩẫăằắặẳẵ','e':'èéẹẻẽêềếệểễ','i':'ìíịỉĩ',
    'o':'òóọỏõôồốộổỗơờớợởỡ','u':'ùúụủũưừứựửữ','y':'ỳýỵỷỹ','d':'đ'}.entries) {
    value=value.replaceAll(RegExp('[${pair.value}]'),pair.key);
  }
  return value;
}

String? marketProvince(String area) => _marketProvinceByArea[area];

bool isListingMarketArea(String area) => area != hanoiMarket && marketProvince(area) != null;

bool marketIncludesListing(String selected, String listingArea, {bool wholeProvince = false}) {
  if (selected == nationwideMarket) return true;
  if (selected == hanoiMarket) {
    return marketProvince(listingArea) == hanoiProvince ||
        (marketProvince(listingArea) == null && listingArea.toLowerCase().contains('hà nội'));
  }
  return selected == listingArea ||
      (wholeProvince && marketProvince(selected) != null && marketProvince(selected) == marketProvince(listingArea));
}

const _preferredAreaKey = 'passy.preferred_market_area';

/// Stores only the coarse label chosen by the user, never device coordinates.
Future<String?> loadPreferredPassyArea() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final area = prefs.getString(_preferredAreaKey);
    return area != null && (marketProvince(area) != null || area == nationwideMarket) ? area : null;
  } catch (failure, trace) { reportPassyError(failure, trace, 'location_picker:210');
    return null;
  }
}

/// Approximate reference points used only to order nearby market suggestions.
/// Never use these points as district polygons or a listing's coordinates.
const _areaReferencePoints = <String, (double, double)>{
  'Cầu Giấy': (21.0369, 105.7826),
  'Ba Đình': (21.0364, 105.8284),
  'Thanh Xuân': (20.9940, 105.8110),
};

class NearbyAreaSuggestion {
  final String area;
  final double referenceDistanceKm;
  const NearbyAreaSuggestion(this.area, this.referenceDistanceKm);
}

/// Returns suggestions, not a reverse-geocoded address. A low-accuracy fix or
/// a point far from all supported market areas must not silently select Hanoi.
List<NearbyAreaSuggestion> nearbyPassyAreas(
  double latitude,
  double longitude, {
  required double accuracyMeters,
}) {
  if (!latitude.isFinite ||
      !longitude.isFinite ||
      latitude.abs() > 90 ||
      longitude.abs() > 180 ||
      !accuracyMeters.isFinite ||
      accuracyMeters < 0 ||
      accuracyMeters > 3000) {
    return [];
  }
  double radians(double degrees) => degrees * math.pi / 180;
  final results = _areaReferencePoints.entries
      .map((entry) {
        final latDelta = radians(entry.value.$1 - latitude);
        final lonDelta = radians(entry.value.$2 - longitude);
        final a =
            math.pow(math.sin(latDelta / 2), 2) +
            math.cos(radians(latitude)) *
                math.cos(radians(entry.value.$1)) *
                math.pow(math.sin(lonDelta / 2), 2);
        final km = 6371 * 2 * math.asin(math.sqrt(a.clamp(0, 1)));
        return NearbyAreaSuggestion(entry.key, km);
      })
      .where((entry) => entry.referenceDistanceKm <= 6)
      .toList();
  results.sort(
    (a, b) => a.referenceDistanceKm.compareTo(b.referenceDistanceKm),
  );
  return results;
}

/// The only persisted result is an existing coarse market-area label. Device
/// coordinates are used transiently for optional reverse geocoding.
Future<String?> showLocationPicker(
  BuildContext context, {
  required String currentArea,
  bool forListing = false,
  bool remember = true,
}) async {
  final area = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _LocationPicker(currentArea: currentArea, forListing: forListing),
  );
  if (remember && area != null) {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_preferredAreaKey, area);
    } catch (failure, trace) { reportPassyError(failure, trace, 'location_picker:284');
      // Storage may be unavailable in private browsing; selection still works.
    }
  }
  return area;
}

class _LocationPicker extends StatefulWidget {
  final String currentArea;
  final bool forListing;
  const _LocationPicker({required this.currentArea, required this.forListing});

  @override
  State<_LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends State<_LocationPicker> {
  bool locating = false;
  String? message;
  bool canOpenSettings = false;
  List<NearbyAreaSuggestion> suggestions = [];
  String query = '';
  String get defaultProvince => marketProvince(widget.currentArea) ?? hanoiProvince;
  DeviceLocationRequest? lookup;

  @override
  void dispose() {
    // Closing the sheet stops the location request too.
    lookup?.cancel();
    super.dispose();
  }

  Future<void> locate() async {
    setState(() {
      locating = true;
      message = null;
      canOpenSettings = false;
      suggestions = [];
    });
    try {
      // On web, getCurrentPosition itself requests permission. Checking the
      // Permissions API first can wrongly reject Safari/unsupported browsers.
      if (!kIsWeb) {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw const _LocationFailure(
            'Dịch vụ vị trí đang tắt. Bật vị trí trên thiết bị hoặc chọn khu vực bên dưới.',
          );
        }
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.deniedForever) {
          throw const _LocationFailure(
            'Quyền vị trí đã bị chặn. Bạn có thể mở cài đặt hoặc chọn khu vực bằng tay.',
            settings: true,
          );
        }
        if (permission == LocationPermission.denied) {
          throw const _LocationFailure(
            'Bạn chưa cho phép truy cập vị trí. Vẫn có thể chọn khu vực bên dưới.',
          );
        }
      }
      lookup?.cancel();
      final request = lookup = DeviceLocationRequest();
      final position = await request.locate();
      if (!mounted || request.cancelled) return;
      final match = position.accuracy <= 1000 ? await suggestedMarketArea(position.latitude, position.longitude) : null;
      final nearby = match != null ? [NearbyAreaSuggestion(match,0)] : nearbyPassyAreas(
        position.latitude,
        position.longitude,
        accuracyMeters: position.accuracy,
      );
      if (!mounted) return;
      setState(() {
        suggestions = nearby;
        message = position.accuracy > 3000
            ? 'Vị trí nhận được chưa đủ chính xác để gợi ý. Hãy chọn khu vực bằng tay.'
            : nearby.isEmpty
            ? 'Chưa có gợi ý tại vị trí này. Tìm tỉnh, phường hoặc xã trong ô tìm kiếm.'
            : 'Đã tìm được các khu vực gần bạn. Hãy chọn khu vực muốn xem tin.';
      });
    } on TimeoutException {
      if (mounted) {
        setState(
          () => message = 'Chưa lấy được vị trí sau 12 giây. Bạn có thể thử lại hoặc chọn khu vực bằng tay.',
        );
      }
    } on _LocationFailure catch (e) {
      if (mounted) {
        setState(() {
          message = e.message;
          canOpenSettings = e.settings;
        });
      }
    } on PermissionDeniedException {
      if (mounted) {
        setState(
          () => message = 'Quyền vị trí chưa được cấp. Cho phép vị trí trong cài đặt trình duyệt/thiết bị hoặc chọn khu vực bên dưới.',
        );
      }
    } on LocationServiceDisabledException {
      if (mounted) {
        setState(
          () => message =
              'Dịch vụ vị trí đang tắt. Bạn vẫn có thể chọn khu vực bằng tay.',
        );
      }
    } catch (failure, trace) { reportPassyError(failure, trace, 'location_picker:387');
      if (mounted) {
        setState(
          () => message = 'Không lấy được vị trí trên thiết bị này. Hãy kiểm tra quyền vị trí hoặc chọn khu vực bên dưới.',
        );
      }
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final normalizedQuery = _searchKey(query);
    final localAreas = normalizedQuery.isEmpty
        ? marketAreasByProvince[defaultProvince]!
        : searchMarketAreaLabels(query, limit: 100);
    final showHanoi = !widget.forListing &&
        (normalizedQuery.isEmpty || _searchKey(hanoiMarket).contains(normalizedQuery));
    return SafeArea(
      child: SizedBox(
        height: math.min(MediaQuery.sizeOf(context).height * .82, 720),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: 20),
                    child: PassyText(
                      'Chọn khu vực',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Đóng chọn khu vực'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: TextField(
                onChanged: (value) => setState(() => query = value),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: tr('Tìm theo tỉnh, phường hoặc xã'),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                children: [
                  if (normalizedQuery.isEmpty) ...[
                    const SizedBox(height: 8),
                    const PassyText(
                      'Chọn phường hoặc xã để xem chợ quanh khu vực đó.',
                      style: TextStyle(fontSize: 15),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: locating ? null : locate,
                      icon: locating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location_rounded, size: 20),
                      label: PassyText(
                        locating ? 'Đang lấy vị trí…' : 'Dùng vị trí hiện tại',
                      ),
                    ),
                    const SizedBox(height: 10),
                    PassyText(
                      'Chỉ lấy vị trí khi bạn bấm nút. Passy dùng dịch vụ bản đồ để gợi ý khu vực từ tọa độ. Bạn chọn khu vực muốn dùng.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                    if (message != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        liveRegion: true,
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: PassyText(
                            message!,
                            style: const TextStyle(height: 1.5),
                          ),
                        ),
                      ),
                    ],
                    if (canOpenSettings && !kIsWeb)
                      TextButton(
                        onPressed: () async {
                          await Geolocator.openAppSettings();
                        },
                        child: const PassyText('Mở cài đặt quyền vị trí'),
                      ),
                    if (suggestions.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      const PassyText(
                        'Gợi ý gần vị trí của bạn',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      PassyText(
                        'Hãy xác nhận tên phường, xã trước khi chọn.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final entry in suggestions)
                        _areaTile(entry.area, suggested: true),
                    ],
                    const SizedBox(height: 24),
                  ],
                  if (!widget.forListing && normalizedQuery.isEmpty)
                    _areaTile(nationwideMarket),
                  if (showHanoi) _areaTile(hanoiMarket),
                  if (localAreas.isEmpty && !showHanoi)
                    const PassyText('Không tìm thấy khu vực.'),
                  for (final area in localAreas) _areaTile(area),
                  const SizedBox(height: 12),
                  PassyText(
                    'Tên khu vực dùng để tìm tin đăng, không xác nhận nơi cư trú.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _areaTile(String area, {bool suggested = false}) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      suggested ? Icons.near_me_outlined : Icons.location_on_outlined,
    ),
    title: PassyText(displayMarketArea(area)),
    trailing: area == widget.currentArea
        ? Icon(
            Icons.check_rounded,
            color: Theme.of(context).colorScheme.primary,
          )
        : const Icon(Icons.chevron_right),
    onTap: () => Navigator.pop(context, area),
  );
}

class _LocationFailure implements Exception {
  final String message;
  final bool settings;
  const _LocationFailure(this.message, {this.settings = false});
}

Future<String?> suggestedMarketArea(double lat,double lng) async {
  const key = String.fromEnvironment('PASSY_GOONG_PLACES_KEY');
  if (key.isNotEmpty) {
    try {
      final response = await http.get(Uri.https('rsapi.goong.io', '/v2/geocode', {
        'latlng': '$lat,$lng', 'api_key': key,
      })).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        final matches = <String>{};
        for (final result in json['results'] as List) {
          final compound = result['compound'];
          if (compound is! Map) continue;
          final province = _areaLookupKey('${compound['province'] ?? ''}');
          final commune = _areaLookupKey('${compound['commune'] ?? compound['ward'] ?? ''}');
          if (province.isEmpty || commune.isEmpty) continue;
          for (final entry in vietnamAreas.entries.where((e) => _areaLookupKey(e.key) == province)) {
            for (final name in entry.value.values.where((name) => _areaLookupKey(name) == commune)) {
              matches.add(officialMarketArea(entry.key, name));
            }
          }
        }
        if (matches.length == 1) return matches.single;
      }
    } catch (failure, trace) { reportPassyError(failure, trace, 'location_picker:593');
      // Keep manual area selection available when reverse geocoding fails.
    }
  }
  final raw = await googleAreaComponents(lat,lng);
  if (raw == null) return null;
  String normalized(String value) => value.trim().toLowerCase()
    .replaceFirst(RegExp(r'^(tỉnh|thành phố|phường|xã|đặc khu)\s+'),'');
  final candidates=<String>{};
  for(final parts in jsonDecode(raw) as List) {
    final components=List<Map>.from(parts);
    if (!components.any((p)=>p['types'].contains('country') && p['short_name']=='VN')) continue;
    final provinces=components.where((p)=>p['types'].contains('administrative_area_level_1'))
      .map((p)=>normalized(p['long_name']));
    for(final province in vietnamAreas.keys.where((p)=>provinces.contains(normalized(p)))) {
      for(final p in components.where((p)=> (p['types'] as List).any((t)=>['administrative_area_level_2',
        'administrative_area_level_3','sublocality_level_1','locality'].contains(t)))) {
        for(final ward in vietnamAreas[province]!.values.where((w)=>normalized(w)==normalized(p['long_name']))) {
          candidates.add(officialMarketArea(province,ward));
        }
      }
    }
  }
  return candidates.length == 1 ? candidates.single : null;
}

String _areaLookupKey(String value) => _searchKey(value)
    .replaceFirst(RegExp(r'^(tinh|thanh pho|phuong|xa|dac khu|tp[.]?)\s+'), '');

final _marketAreaSearchIndex = [
  for (final province in vietnamAreas.entries)
    for (final unit in province.value.values)
      (
        label: officialMarketArea(province.key, unit),
        name: _searchKey(unit),
        text: _searchKey('$unit ${province.key}'),
      ),
];

final _marketAreasBySearchableProvince = {
  for (final province in marketAreasByProvince.entries)
    _areaLookupKey(province.key): province.value,
};

List<String> searchMarketAreaLabels(String query, {int limit = 25}) {
  final normalized = _searchKey(query);
  final provinceAreas = _marketAreasBySearchableProvince[_areaLookupKey(query)];
  if (provinceAreas != null) return provinceAreas.take(limit).toList();

  final words = normalized.split(RegExp(r'[^a-z0-9]+'))
      .where((word) => word.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  final phrase = words.join(' ');
  final primary = <String>[];
  final secondary = <String>[];
  for (final entry in _marketAreaSearchIndex) {
    if (entry.name.contains(phrase)) {
      primary.add(entry.label);
    } else if (words.every(entry.text.contains)) {
      secondary.add(entry.label);
    }
  }
  return [...primary, ...secondary].take(limit).toList();
}

Future<(double, double)?> findMarketAreaCenter(String label) async {
  const key = String.fromEnvironment('PASSY_GOONG_PLACES_KEY');
  final province = marketProvince(label);
  if (key.isEmpty || province == null) return null;
  try {
    final response = await http.get(Uri.https('rsapi.goong.io', '/v2/geocode', {
      'address': label.contains(' · ') ? label.replaceAll(' · ', ', ') : '$label, $province',
      'api_key': key,
    })).timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;
    final results = jsonDecode(utf8.decode(response.bodyBytes))['results'] as List;
    final location = results.firstOrNull?['geometry']?['location'];
    if (location == null) return null;
    return ((location['lat'] as num).toDouble(), (location['lng'] as num).toDouble());
  } catch (failure, trace) { reportPassyError(failure, trace, 'location_picker:672');
    return null;
  }
}

String displayMarketArea(String label, {bool short = false}) {
  if (label.isEmpty || label == nationwideMarket || label == hanoiMarket) return label;
  final parts = label.split(' · ');
  String stripPrefix(String value) => value.trim().replaceFirst(
    RegExp(r'^(phường|xã|đặc khu|tỉnh|thành phố)\s+', caseSensitive: false), '');
  final unit = stripPrefix(parts.first);
  if (short) return unit;
  final province = parts.length > 1 ? parts.last : marketProvince(label);
  return province == null ? unit : '$unit · ${stripPrefix(province)}';
}
