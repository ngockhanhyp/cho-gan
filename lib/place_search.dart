import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const _key = String.fromEnvironment('PASSY_PLACES_KEY');
const placeSearchEnabled = _key != '';

class PlaceSearchBox extends StatefulWidget {
  final void Function(double lat, double lng) onSelected;
  const PlaceSearchBox({super.key, required this.onSelected});
  @override
  State<PlaceSearchBox> createState() => _PlaceSearchBoxState();
}

class _PlaceSearchBoxState extends State<PlaceSearchBox> {
  Timer? delay;
  final input = TextEditingController();
  List<Map> matches = [];
  String? error;
  int revision = 0;
  String token = _token();
  static String _token() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  void search(String text) {
    delay?.cancel();
    final version = ++revision;
    setState(() {
      matches = [];
      error = null;
    });
    if (text.trim().length < 2) return;
    delay = Timer(const Duration(milliseconds: 350), () async {
      try {
        final reply = await http
            .post(
              Uri.https('places.googleapis.com', '/v1/places:autocomplete'),
              headers: {
                'Content-Type': 'application/json',
                'X-Goog-Api-Key': _key,
              },
              body: jsonEncode({
                'input': text.trim(),
                'includedRegionCodes': ['vn'],
                'languageCode': 'vi',
                'sessionToken': token,
              }),
            )
            .timeout(const Duration(seconds: 10));
        if (reply.statusCode != 200) throw StateError('Places unavailable');
        final items =
            jsonDecode(utf8.decode(reply.bodyBytes))['suggestions'] as List? ??
            [];
        if (mounted && version == revision)
          setState(
            () => matches = [
              for (final item in items.take(5))
                if (item['placePrediction'] is Map)
                  item['placePrediction'] as Map,
            ],
          );
      } catch (_) {
        if (mounted && version == revision)
          setState(
            () => error = 'Chưa tải được gợi ý. Bạn có thể chọn trên bản đồ.',
          );
      }
    });
  }

  Future<void> choose(Map prediction) async {
    final version = ++revision;
    try {
      final uri = Uri.https(
        'places.googleapis.com',
        '/v1/places/${prediction['placeId']}',
        {'sessionToken': token},
      );
      final reply = await http
          .get(
            uri,
            headers: {'X-Goog-Api-Key': _key, 'X-Goog-FieldMask': 'location'},
          )
          .timeout(const Duration(seconds: 10));
      if (reply.statusCode != 200) throw StateError('Place unavailable');
      final p = jsonDecode(reply.body)['location'];
      if (!mounted || version != revision) return;
      widget.onSelected(
        (p['latitude'] as num).toDouble(),
        (p['longitude'] as num).toDouble(),
      );
      setState(() {
        input.text = prediction['text']['text'];
        matches = [];
        token = _token();
      });
    } catch (_) {
      if (mounted && version == revision)
        setState(() => error = 'Chưa lấy được tọa độ địa điểm.');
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
          hintText: 'Tìm địa chỉ hoặc địa điểm',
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
                  title: Text(match['text']['text']),
                  onTap: () => choose(match),
                ),
            ],
          ),
        ),
    ],
  );
}
