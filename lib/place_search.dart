import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'error_report.dart';

const _key = String.fromEnvironment('PASSY_PLACES_KEY');
const _goongKey = String.fromEnvironment('PASSY_GOONG_PLACES_KEY');
const placeSearchEnabled = _goongKey != '' || _key != '';

String newPlaceSearchToken() {
  final random = Random.secure();
  return List.generate(24, (_) => random.nextInt(16).toRadixString(16)).join();
}

Future<List<({String id, String label})>> findPlaceSuggestions(
  String query, {required String token}
) async {
  if (!placeSearchEnabled || query.trim().length < 2) return [];
  final reply = await (_goongKey != ''
      ? http.get(Uri.https('rsapi.goong.io', '/v2/place/autocomplete', {
          'input': query.trim(), 'limit': '5', 'api_key': _goongKey,
        }))
      : http.post(Uri.https('places.googleapis.com', '/v1/places:autocomplete'),
          headers: {'Content-Type': 'application/json', 'X-Goog-Api-Key': _key},
          body: jsonEncode({
            'input': query.trim(), 'includedRegionCodes': ['vn'],
            'languageCode': 'vi', 'sessionToken': token,
          }))).timeout(const Duration(seconds: 10));
  if (reply.statusCode != 200) throw StateError('Places unavailable');
  final body = jsonDecode(utf8.decode(reply.bodyBytes));
  if (_goongKey != '' && body['status'] != 'OK' && body['status'] != 'ZERO_RESULTS') {
    throw StateError('Goong places unavailable');
  }
  final suggestions = body[_goongKey != '' ? 'predictions' : 'suggestions'] as List? ?? [];
  return [
    for (final entry in suggestions.take(5))
      if (entry is Map)
        if ((_goongKey != '' ? entry : entry['placePrediction']) case final Map place)
          if ((_goongKey != '' ? place['place_id'] : place['placeId']) case final String id)
            if ((_goongKey != '' ? place['description'] : (place['text'] as Map?)?['text']) case final String label)
              (id: id, label: label),
  ];
}

Future<({double lat, double lng})> resolvePlaceSuggestion(String id, {required String token}) async {
  if (!placeSearchEnabled) throw StateError('Places unavailable');
  final goong = _goongKey != '';
  final uri = goong ? Uri.https('rsapi.goong.io', '/v2/place/detail', {'place_id': id, 'api_key': _goongKey})
      : Uri.https('places.googleapis.com', '/v1/places/$id', {'sessionToken': token});
  final response = await http.get(uri, headers: goong ? null : {
    'X-Goog-Api-Key': _key, 'X-Goog-FieldMask': 'location',
  }).timeout(const Duration(seconds: 10));
  if (response.statusCode != 200) throw StateError('Place unavailable');
  final body = jsonDecode(utf8.decode(response.bodyBytes));
  if (goong && body['status'] != 'OK') throw StateError('Goong place unavailable');
  final location = goong ? body['result']['geometry']['location'] : body['location'];
  return (lat: (location[goong ? 'lat' : 'latitude'] as num).toDouble(),
    lng: (location[goong ? 'lng' : 'longitude'] as num).toDouble());
}

class PlaceSearchBox extends StatefulWidget {
  final void Function(double lat, double lng) onSelected;
  final ValueChanged<String>? onQueryChanged;
  final void Function(String, double, double)? onAddressSelected;
  final String hint;
  const PlaceSearchBox({
    super.key,
    required this.onSelected,
    this.onQueryChanged,
    this.onAddressSelected,
    this.hint = 'Tìm địa chỉ, tòa nhà hoặc điểm hẹn',
  });
  @override
  State<PlaceSearchBox> createState() => _PlaceSearchBoxState();
}

class _PlaceSearchBoxState extends State<PlaceSearchBox> {
  Timer? delay;
  final input = TextEditingController();
  List<({String id, String label})> matches = [];
  String? error;
  int revision = 0;
  String token = newPlaceSearchToken();

  void search(String text) {
    widget.onQueryChanged?.call(text);
    delay?.cancel();
    final version = ++revision;
    setState(() {
      matches = [];
      error = null;
    });
    if (text.trim().length < 2) return;
    delay = Timer(const Duration(milliseconds: 350), () async {
      try {
        final values = await findPlaceSuggestions(text, token: token);
        if (mounted && version == revision) setState(() => matches = values);
      } catch (failure, trace) { reportPassyError(failure, trace, 'place_search:100');
        if (mounted && version == revision) {
          setState(() => error = 'Chưa tải được gợi ý. Bạn có thể chọn trên bản đồ.');
        }
      }
    });
  }

  Future<void> choose(({String id, String label}) prediction) async {
    final version = ++revision;
    try {
      final point = await resolvePlaceSuggestion(prediction.id, token: token);
      if (!mounted || version != revision) return;
      widget.onSelected(point.lat, point.lng);
      widget.onAddressSelected?.call(prediction.label, point.lat, point.lng);
      setState(() {
        input.text = prediction.label;
        matches = [];
        token = newPlaceSearchToken();
      });
    } catch (failure, trace) { reportPassyError(failure, trace, 'place_search:120');
      if (mounted && version == revision) setState(() => error = 'Chưa lấy được tọa độ địa điểm.');
    }
  }

  @override
  void dispose() {
    delay?.cancel();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        controller: input,
        onChanged: search,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: widget.hint,
          errorText: error,
        ),
      ),
      if (matches.isNotEmpty)
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 180),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final match in matches)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(match.label),
                  onTap: () => choose(match),
                ),
            ],
          ),
        ),
    ],
  );
}
