part of 'cloud_app.dart';

/// Ghi hành vi để quản trị: lượt xem tin, bấm liên hệ, lưu tin, chia sẻ, tìm kiếm, đổi bộ lọc.
/// Gom theo lô và gửi vài giây một lần qua hàm `track_events`; lỗi mạng chỉ làm mất vài
/// sự kiện, không bao giờ làm phiền người dùng.
class PassyAnalytics {
  PassyAnalytics._();
  static final instance = PassyAnalytics._();

  /// Mã ngẫu nhiên cho mỗi lần mở app, để đếm phiên mà không gắn với thiết bị.
  final String session = List.generate(16, (_) => Random().nextInt(36).toRadixString(36)).join();
  final List<Map<String, dynamic>> _queue = [];
  Timer? _timer;
  bool _sending = false;
  bool _started = false;

  String get _platform => kIsWeb ? 'web' : defaultTargetPlatform.name;

  void start() {
    if (_started) return;
    _started = true;
    track('session_start');
  }

  void track(String event, {String? listingId, String? query, int? count, Map<String, dynamic>? props}) {
    if (_queue.length >= 200) return;
    _queue.add({
      'event': event,
      'session': session,
      'platform': _platform,
      if (listingId != null) 'listing': listingId,
      if (query != null && query.trim().isNotEmpty) 'query': query.trim(),
      if (count != null) 'count': count,
      if (props != null && props.isNotEmpty) 'props': props,
    });
    if (_queue.length >= 20) {
      unawaited(flush());
    } else {
      _timer ??= Timer(const Duration(seconds: 5), () => unawaited(flush()));
    }
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    if (_sending || _queue.isEmpty) return;
    _sending = true;
    final batch = _queue.take(50).toList();
    _queue.removeRange(0, batch.length);
    try {
      await db.rpc('track_events', params: {'events': batch});
    } catch (_) {
      // Ghi số liệu không quan trọng bằng việc dùng app: bỏ lô này.
    } finally {
      _sending = false;
      if (_queue.isNotEmpty) _timer ??= Timer(const Duration(seconds: 5), () => unawaited(flush()));
    }
  }
}

final passyAnalytics = PassyAnalytics.instance;
