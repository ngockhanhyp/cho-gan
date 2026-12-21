/// Pure helpers for the staff chat monitor (no Flutter, no network), so they can be tested.
library;

/// Vietnam time (UTC+7, no daylight saving). Staff read chats in Vietnam time
/// whatever the device clock is set to.
DateTime vnTime(DateTime t) => t.toUtc().add(const Duration(hours: 7));

DateTime? parseVn(Object? iso) {
  final t = DateTime.tryParse('${iso ?? ''}');
  return t == null ? null : vnTime(t);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// "14:05" in Vietnam time.
String vnClock(DateTime t) {
  final v = vnTime(t);
  return '${_two(v.hour)}:${_two(v.minute)}';
}

/// "Hôm nay", "Hôm qua" or "21/12/2026", for a day separator in a chat.
String vnDayLabel(DateTime t, DateTime now) {
  final v = vnTime(t), n = vnTime(now);
  final day = DateTime.utc(v.year, v.month, v.day), today = DateTime.utc(n.year, n.month, n.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Hôm nay';
  if (diff == 1) return 'Hôm qua';
  return '${_two(v.day)}/${_two(v.month)}/${v.year}';
}

/// Short time for a conversation row: clock today, "Hôm qua", else day/month.
String vnShortStamp(DateTime t, DateTime now) {
  final label = vnDayLabel(t, now);
  if (label == 'Hôm nay') return vnClock(t);
  if (label == 'Hôm qua') return label;
  final v = vnTime(t);
  return v.year == vnTime(now).year ? '${_two(v.day)}/${_two(v.month)}' : label;
}

bool sameVnDay(DateTime a, DateTime b) {
  final x = vnTime(a), y = vnTime(b);
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

/// "Chờ trả lời 5 giờ", "Chờ trả lời 2 ngày".
String waitingLabel(Duration d) {
  if (d.inDays >= 1) return 'Chờ trả lời ${d.inDays} ngày';
  if (d.inHours >= 1) return 'Chờ trả lời ${d.inHours} giờ';
  return 'Chờ trả lời ${d.inMinutes} phút';
}

/// Who wrote a message: 'buyer', 'seller' or 'staff' (Passy hỗ trợ). A message
/// from anyone but the two members of the conversation can only come from staff.
String chatRole(Object? sender, Object? buyer, Object? seller) {
  if (sender != null && sender == buyer) return 'buyer';
  if (sender != null && sender == seller) return 'seller';
  return 'staff';
}

/// Whether a message in a member's own chat was written by Passy support.
bool isSupportMessage(Map message, Map thread) {
  final buyer = thread['buyer_id'], seller = thread['seller_id'];
  if (buyer == null || seller == null) return false;
  return chatRole(message['sender_id'], buyer, seller) == 'staff';
}

const supportName = 'Passy hỗ trợ';

/// Labels for the staff push setting.
const chatAlertModes = {
  'all': 'Mọi tin mới (gom 10 phút mỗi cuộc chat)',
  'new': 'Chỉ khi có cuộc trò chuyện mới',
  'off': 'Tắt thông báo đẩy',
};

/// The admin route a notification opens: "threads" or "threads:<conversation id>".
({String section, String? thread}) adminRoute(String? initial) {
  final value = initial ?? 'overview';
  if (value.startsWith('threads:')) {
    final id = value.substring('threads:'.length);
    return (section: 'threads', thread: id.isEmpty ? null : id);
  }
  return (section: value, thread: null);
}
