import 'package:cho_gan/data/chat_repository.dart';
import 'package:cho_gan/data/listing_repository.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
