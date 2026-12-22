import 'dart:convert';

import 'package:cho_gan/data/chat_repository.dart';
import 'package:cho_gan/data/listing_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('Listing view reads typed fields from a row', () {
    final item = Listing({'id': 'a', 'title': 'Bàn', 'price': 0, 'category': 'Khác', 'handled_by_passy': true});
    expect(item.isGift, isTrue);
    expect(item.handledByPassy, isTrue);
    expect(Listing({'id': 'b', 'price': 5000, 'category': 'Cho tặng'}).isGift, isTrue);
    expect(Listing({'id': 'c', 'price': 5000, 'category': 'Sách'}).isGift, isFalse);
  });

  test('Chat closes only 24 hours after a completed appointment', () {
    final now = DateTime.utc(2026, 12, 19, 12);
    expect(Appointment({'id': 'x', 'completed_at': '2026-12-18T11:00:00Z'}).endedBefore(now), isTrue);
    expect(Appointment({'id': 'y', 'completed_at': '2026-12-19T00:00:00Z'}).endedBefore(now), isFalse);
    expect(Appointment({'id': 'z'}).endedBefore(now), isFalse);
    final message = ChatMessage({'id': 'm', 'sender_id': 's', 'message_reactions': [{'emoji': '👍', 'user_id': 'u'}]});
    expect(message.body, '');
    expect(message.reactions.single['emoji'], '👍');
  });

  test('Market feed sends the viewer location and continues from the last score', () async {
    final sent = <Map<String, dynamic>>[];
    final client = SupabaseClient('https://test.supabase.co', 'test-public-key',
        httpClient: MockClient((request) async {
          sent.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('[]', 200, headers: {'content-type': 'application/json'}, request: request);
        }));
    final repository = ListingRepository(client);
    await repository.marketPage(const MarketQuery(nearLat: 21.03, nearLng: 105.85),
        after: {'id': 'x', 'created_at': '2026-12-20T00:00:00Z', '_score': 499415.04});
    await repository.marketPage(const MarketQuery(term: 'ban'));
    expect(sent.first['near_lat'], 21.03);
    expect(sent.first['near_lng'], 105.85);
    expect(sent.first['before_score'], 499415.04);
    expect(sent.first['before_id'], 'x');
    expect(sent.last.containsKey('near_lat'), isFalse);
    expect(sent.last['term'], 'ban');
  });
}
