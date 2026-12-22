// Phần tính toán thuần của trang Báo cáo quản trị: định dạng số, so sánh kỳ,
// và tự chọn những điểm đáng bàn trong buổi họp. Không phụ thuộc giao diện để dễ kiểm thử.

/// Một điểm cần bàn được rút ra từ số liệu.
class ReportInsight {
  const ReportInsight(this.title, this.detail, {this.tone = InsightTone.info, this.weight = 0});
  final String title, detail;
  final InsightTone tone;
  final int weight;
}

enum InsightTone { good, warn, info }

num reportNum(Object? v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;

/// Thay đổi phần trăm so với kỳ trước; null khi kỳ trước bằng 0.
double? pctChange(Object? current, Object? previous) {
  final c = reportNum(current), p = reportNum(previous);
  if (p == 0) return null;
  return (c - p) / p * 100;
}

String _group(int n) {
  final s = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return n < 0 ? '-$b' : '$b';
}

String _decimal(double v, int digits) {
  final s = v.toStringAsFixed(digits);
  final trimmed = s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  return trimmed.replaceAll('.', ',');
}

/// 1234 -> "1.234".
String countText(Object? v) => _group(reportNum(v).round());

/// 35350000 -> "35,4 tr", 1250000000 -> "1,25 tỷ", 250000 -> "250k".
String moneyShort(Object? v) {
  final n = reportNum(v).toDouble();
  if (n.abs() >= 1e9) return '${_decimal(n / 1e9, 2)} tỷ';
  if (n.abs() >= 1e6) return '${_decimal(n / 1e6, 1)} tr';
  if (n.abs() >= 1e3) return '${_decimal(n / 1e3, 0)}k';
  return _group(n.round());
}

/// Tỷ lệ dạng "45%" (hoặc "—" khi mẫu số bằng 0).
String ratioText(Object? part, Object? whole, {int digits = 0}) {
  final w = reportNum(whole);
  if (w == 0) return '—';
  return '${_decimal(reportNum(part) / w * 100, digits)}%';
}

String pctText(double? v) {
  if (v == null) return 'mới';
  final sign = v > 0 ? '+' : '';
  return '$sign${_decimal(v, v.abs() >= 10 ? 0 : 1)}%';
}

/// "26,5 giờ" hoặc "2,1 ngày".
String hoursText(Object? v) {
  if (v == null) return '—';
  final h = reportNum(v).toDouble();
  if (h >= 48) return '${_decimal(h / 24, 1)} ngày';
  if (h < 1) return '${(h * 60).round()} phút';
  return '${_decimal(h, 1)} giờ';
}

/// Ngày yyyy-mm-dd -> "21/12".
String shortDay(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  if (d == null) return '';
  return '${d.day}/${d.month}';
}

Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _list(Object? v) =>
    v is List ? [for (final x in v) if (x is Map) Map<String, dynamic>.from(x)] : const [];

/// Tự đưa lên những chỉ số lệch nhiều nhất hoặc đáng lo, tối đa [limit] điểm.
List<ReportInsight> reportInsights(Map<String, dynamic> r, {int limit = 6}) {
  final cur = _map(r['current']), prev = _map(r['previous']), totals = _map(r['totals']);
  if (cur.isEmpty) return const [];
  final out = <ReportInsight>[];
  final period = periodText(r);

  void trend(String key, String name, {int weight = 5}) {
    final c = reportNum(cur[key]), p = reportNum(prev[key]);
    final change = pctChange(c, p);
    if (change == null) {
      if (c > 0) out.add(ReportInsight('$name: ${countText(c)} trong $period', 'Kỳ trước chưa có số nào để so sánh.', weight: weight - 2));
      return;
    }
    if (change >= 25) {
      out.add(ReportInsight('$name tăng ${pctText(change)}', '${countText(c)} trong $period, kỳ trước ${countText(p)}.',
          tone: InsightTone.good, weight: weight + (change / 25).floor()));
    } else if (change <= -20) {
      out.add(ReportInsight('$name giảm ${pctText(change)}', '${countText(c)} trong $period, kỳ trước ${countText(p)}. Nên tìm nguyên nhân.',
          tone: InsightTone.warn, weight: weight + 2 + (change.abs() / 25).floor()));
    }
  }

  trend('deals', 'Giao dịch hoàn tất', weight: 8);
  trend('new_listings', 'Tin đăng mới', weight: 7);
  trend('conversations', 'Cuộc chat hỏi mua', weight: 6);
  trend('active_users', 'Người dùng hoạt động', weight: 6);

  final newAccounts = reportNum(cur['new_accounts']);
  if (newAccounts == 0) {
    out.add(ReportInsight('Không có tài khoản mới trong $period',
        'Cần thêm kênh thu hút người dùng mới (bài đăng, hội nhóm, giới thiệu bạn bè).', tone: InsightTone.warn, weight: 9));
  } else {
    trend('new_accounts', 'Tài khoản mới', weight: 7);
  }

  final listed = reportNum(cur['new_listings']), asked = reportNum(cur['listings_asked']);
  final funnel = _map(r['funnel']);
  final fl = reportNum(funnel['listed']), fa = reportNum(funnel['asked']);
  if (fl >= 5 && fa / fl < 0.4) {
    out.add(ReportInsight('Chỉ ${ratioText(fa, fl)} tin mới có người hỏi',
        'Nhu cầu chưa theo kịp nguồn cung. Cân nhắc đẩy người mua hơn đẩy người bán.', tone: InsightTone.warn, weight: 8));
  } else if (fl >= 5 && fa / fl >= 0.6) {
    out.add(ReportInsight('${ratioText(fa, fl)} tin mới đã có người hỏi',
        'Người mua đang theo kịp. Có thể tăng nguồn cung ở danh mục bán chạy.', tone: InsightTone.good, weight: 5));
  }
  if (listed == 0 && asked > 0) {
    out.add(const ReportInsight('Không có tin mới nhưng vẫn có người hỏi', 'Nên kêu gọi người bán đăng thêm.', tone: InsightTone.warn, weight: 8));
  }

  final active = reportNum(totals['active_listings']), stale = reportNum(totals['stale_listings']);
  if (active >= 10 && stale / active >= 0.25) {
    out.add(ReportInsight('${countText(stale)} tin đang bán quá 7 ngày chưa ai hỏi',
        'Chiếm ${ratioText(stale, active)} tin đang bán. Có thể gợi ý người bán giảm giá, thêm ảnh hoặc đăng lại.',
        tone: InsightTone.warn, weight: 6));
  }

  final replyRate = cur['reply_rate'];
  if (replyRate != null && reportNum(replyRate) < 70 && reportNum(cur['conversations']) >= 5) {
    out.add(ReportInsight('Người bán chỉ trả lời ${countText(replyRate)}% cuộc chat',
        'Người mua hỏi mà không được trả lời sẽ rời đi. Nên nhắc người bán qua thông báo.', tone: InsightTone.warn, weight: 7));
  }

  final openReports = reportNum(totals['reports_open']);
  if (openReports > 0) {
    out.add(ReportInsight('$openReports báo cáo vi phạm chưa xử lý', 'Xử lý sớm để giữ niềm tin của người dùng.',
        tone: InsightTone.warn, weight: 6 + openReports.clamp(0, 4).toInt()));
  }

  final provinces = _list(r['provinces']);
  final totalListings = reportNum(totals['listings']);
  if (provinces.isNotEmpty && totalListings >= 10) {
    final top = provinces.first;
    final share = reportNum(top['listings']) / totalListings;
    if (share >= 0.5) {
      out.add(ReportInsight('${ratioText(top['listings'], totalListings)} tin tập trung ở ${top['name']}',
          'Thị trường còn hẹp. Có thể chọn một khu vực thứ hai để mở rộng.', weight: 4));
    }
  }

  final cats = _list(r['categories']).where((c) => reportNum(c['listings']) >= 5).toList();
  if (cats.length >= 3) {
    double rate(Map c) => reportNum(c['asked']) / reportNum(c['listings']);
    cats.sort((a, b) => rate(b).compareTo(rate(a)));
    final best = cats.first, worst = cats.last;
    out.add(ReportInsight('${best['name']} được hỏi nhiều nhất (${ratioText(best['asked'], best['listings'])} tin)',
        '${worst['name']} thấp nhất (${ratioText(worst['asked'], worst['listings'])}). Nên tập trung nguồn cung vào danh mục được hỏi nhiều.',
        weight: 4));
  }

  final cohorts = _list(r['cohorts']).where((c) => reportNum(c['size']) >= 3).toList();
  if (cohorts.isNotEmpty) {
    final kept = [for (final c in cohorts) if (c['kept'] is List && (c['kept'] as List).length > 1) reportNum((c['kept'] as List)[1])];
    if (kept.isNotEmpty) {
      final avg = kept.reduce((a, b) => a + b) / kept.length;
      if (avg < 30) {
        out.add(ReportInsight('Chỉ khoảng ${avg.round()}% người mới quay lại tuần sau',
            'Giữ chân người dùng còn yếu. Nên có thông báo gợi ý tin mới hoặc ưu đãi lần đăng thứ hai.', tone: InsightTone.warn, weight: 6));
      }
    }
  }

  out.sort((a, b) => b.weight.compareTo(a.weight));
  return out.take(limit).toList();
}

/// "30 ngày qua" cho kỳ có sẵn, "từ 1/12 đến 15/12" cho khoảng ngày tự chọn.
String periodText(Map<String, dynamic> r) => r['custom'] == true
    ? 'từ ${shortDay(r['from'])} đến ${shortDay(r['to'])}'
    : '${reportNum(r['days']).toInt()} ngày qua';

/// Ngày theo lịch Việt Nam (UTC+7), bỏ giờ.
DateTime vietnamToday([DateTime? now]) {
  final t = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
  return DateTime(t.year, t.month, t.day);
}

/// yyyy-mm-dd để gửi lên máy chủ.
String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Các kỳ chọn nhanh, tính theo ngày hôm nay ở Việt Nam. Tuần bắt đầu từ thứ Hai.
const quickRanges = {
  'today': 'Hôm nay', 'yesterday': 'Hôm qua', 'this_week': 'Tuần này', 'last_week': 'Tuần trước',
  'this_month': 'Tháng này', 'last_month': 'Tháng trước', 'this_year': 'Năm nay',
};

(DateTime, DateTime) quickRange(String key, DateTime today) {
  DateTime day(int offset) => DateTime(today.year, today.month, today.day + offset);
  final toMonday = -(today.weekday - 1);
  return switch (key) {
    'today' => (today, today),
    'yesterday' => (day(-1), day(-1)),
    'this_week' => (day(toMonday), today),
    'last_week' => (day(toMonday - 7), day(toMonday - 1)),
    'this_month' => (DateTime(today.year, today.month, 1), today),
    'last_month' => (DateTime(today.year, today.month - 1, 1), DateTime(today.year, today.month, 0)),
    'this_year' => (DateTime(today.year, 1, 1), today),
    _ => (day(-6), today),
  };
}

/// Câu kết luận đầu trang.
String reportHeadline(Map<String, dynamic> r) {
  final cur = _map(r['current']), prev = _map(r['previous']);
  final deals = reportNum(cur['deals']), listings = reportNum(cur['new_listings']);
  final change = pctChange(cur['deals'], prev['deals']);
  final dealPart = deals == 0
      ? 'chưa có giao dịch hoàn tất nào'
      : '${countText(deals)} giao dịch hoàn tất (${moneyShort(cur['gmv'])})${change == null ? '' : ', ${pctText(change)} so với kỳ trước'}';
  final period = periodText(r);
  return '${period[0].toUpperCase()}${period.substring(1)}: ${countText(listings)} tin mới, ${countText(cur['conversations'])} cuộc chat hỏi mua, $dealPart.';
}
