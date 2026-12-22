import 'package:flutter_test/flutter_test.dart';
import 'package:cho_gan/cloud_app.dart';

void main() {
  final message = {'id': 'm2', 'created_at': '2026-12-22T03:00:00+00:00'};

  test('no server mark means not read on the server', () {
    expect(InboxUpdates.readCovers(null, message), isFalse);
    expect(InboxUpdates.readMark({'conversation_reads': <dynamic>[]}), isNull);
  });

  test('mark on the same message covers it', () {
    expect(InboxUpdates.readCovers({'last_read_message_id': 'm2'}, message), isTrue);
  });

  test('mark at a later time covers an older message', () {
    expect(InboxUpdates.readCovers({
      'last_read_message_id': 'm9',
      'last_read_at': '2026-12-22T03:00:05+00:00',
    }, message), isTrue);
  });

  test('a newer message than the mark stays unread', () {
    expect(InboxUpdates.readCovers({
      'last_read_message_id': 'm1',
      'last_read_at': '2026-12-22T02:59:00+00:00',
    }, message), isFalse);
  });

  test('the embedded mark is picked from the conversation row', () {
    final row = {
      'conversation_reads': [
        {'last_read_message_id': 'm2', 'last_read_at': null, 'meeting_event': 'a:accepted'},
      ],
    };
    expect(InboxUpdates.readMark(row)?['meeting_event'], 'a:accepted');
    expect(InboxUpdates.readCovers(InboxUpdates.readMark(row), message), isTrue);
  });
}
