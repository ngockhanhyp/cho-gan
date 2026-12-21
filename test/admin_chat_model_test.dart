import 'package:cho_gan/admin_chat_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 21, 8, 30); // 15:30 giờ Việt Nam

  test('Chat times are shown in Vietnam time', () {
    expect(vnClock(DateTime.utc(2026, 12, 21, 1, 5)), '08:05');
    expect(vnClock(DateTime.utc(2026, 12, 20, 18, 0)), '01:00'); // đã sang ngày 21 ở Việt Nam
  });

  test('Day separators say today, yesterday or the date', () {
    expect(vnDayLabel(DateTime.utc(2026, 12, 21, 2), now), 'Hôm nay');
    expect(vnDayLabel(DateTime.utc(2026, 12, 20, 18), now), 'Hôm nay');
    expect(vnDayLabel(DateTime.utc(2026, 12, 20, 10), now), 'Hôm qua');
    expect(vnDayLabel(DateTime.utc(2026, 12, 1, 10), now), '01/12/2026');
    expect(sameVnDay(DateTime.utc(2026, 12, 20, 18), DateTime.utc(2026, 12, 21, 2)), isTrue);
  });

  test('Conversation rows use a short stamp', () {
    expect(vnShortStamp(DateTime.utc(2026, 12, 21, 7, 0), now), '14:00');
    expect(vnShortStamp(DateTime.utc(2026, 12, 20, 7, 0), now), 'Hôm qua');
    expect(vnShortStamp(DateTime.utc(2026, 11, 2, 7, 0), now), '02/11');
    expect(vnShortStamp(DateTime.utc(2025, 11, 2, 7, 0), now), '02/11/2025');
  });

  test('Waiting time is written in plain words', () {
    expect(waitingLabel(const Duration(hours: 5, minutes: 10)), 'Chờ trả lời 5 giờ');
    expect(waitingLabel(const Duration(days: 2, hours: 3)), 'Chờ trả lời 2 ngày');
    expect(waitingLabel(const Duration(minutes: 40)), 'Chờ trả lời 40 phút');
  });

  test('A message from neither member is Passy support', () {
    expect(chatRole('b', 'b', 's'), 'buyer');
    expect(chatRole('s', 'b', 's'), 'seller');
    expect(chatRole('admin', 'b', 's'), 'staff');
    final thread = {'buyer_id': 'b', 'seller_id': 's'};
    expect(isSupportMessage({'sender_id': 'admin'}, thread), isTrue);
    expect(isSupportMessage({'sender_id': 'b'}, thread), isFalse);
    expect(isSupportMessage({'sender_id': 'admin'}, {'buyer_id': 'b'}), isFalse);
  });

  test('A notification opens the right conversation in the admin area', () {
    expect(adminRoute('threads:abc'), (section: 'threads', thread: 'abc'));
    expect(adminRoute('threads'), (section: 'threads', thread: null));
    expect(adminRoute('reports'), (section: 'reports', thread: null));
    expect(adminRoute(null), (section: 'overview', thread: null));
  });
}
