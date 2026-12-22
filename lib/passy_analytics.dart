part of 'cloud_app.dart';

/// Ghi hành vi để quản trị: lượt xem tin, bấm liên hệ, lưu tin, chia sẻ, tìm kiếm, đổi bộ lọc.
/// Gom theo lô và gửi qua hàm `track_events`; lỗi mạng chỉ làm mất vài
/// sự kiện, không bao giờ làm phiền người dùng.
class PassyAnalytics {
  PassyAnalytics._();
  static final instance = PassyAnalytics._();

  /// Mã ngẫu nhiên cho mỗi lần mở app, để đếm phiên mà không gắn với thiết bị.
  final String session = List.generate(16, (_) => Random().nextInt(36).toRadixString(36)).join();
  final List<Map<String, dynamic>> _queue = [];
  DateTime? _lastSent;
  bool _sending = false;
  bool _started = false;
  AppLifecycleListener? _lifecycle;

  String get _platform => kIsWeb ? 'web' : defaultTargetPlatform.name;

  void start() {
    if (_started) return;
    _started = true;
    // Gửi nốt sự kiện còn chờ khi người dùng rời app hoặc đóng tab.
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(flush()),
      onPause: () => unawaited(flush()),
      onDetach: () => unawaited(flush()),
    );
    track('session_start');
  }

  /// Không dùng hẹn giờ: gửi ngay khi đã quá 5 giây từ lần gửi trước hoặc có đủ 10 sự kiện;
  /// phần còn lại đi cùng sự kiện kế tiếp hoặc khi app bị ẩn.
  void track(String event, {String? listingId, String? query, int? count, Map<String, dynamic>? props}) {
    // Mở thẳng một liên kết tin cũng là một phiên, dù trang chủ chưa dựng.
    if (!_started) start();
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
    final last = _lastSent;
    if (last == null || _queue.length >= 10 || DateTime.now().difference(last) >= const Duration(seconds: 5)) {
      unawaited(flush());
    }
  }

  Future<void> flush() async {
    if (_sending || _queue.isEmpty) return;
    _sending = true;
    _lastSent = DateTime.now();
    final batch = _queue.take(50).toList();
    _queue.removeRange(0, batch.length);
    try {
      await db.rpc('track_events', params: {'events': batch});
    } catch (_) {
      // Ghi số liệu không quan trọng bằng việc dùng app: bỏ lô này.
    } finally {
      _sending = false;
    }
  }

  void dispose() => _lifecycle?.dispose();
}

final passyAnalytics = PassyAnalytics.instance;
