import 'package:cho_gan/admin_report_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> sample({int dealsNow = 44, int dealsBefore = 29, int newAccounts = 0}) => {
  'days': 30,
  'current': {
    'deals': dealsNow, 'gmv': 35350000, 'new_listings': 203, 'conversations': 137, 'buyers': 65,
    'listings_asked': 116, 'active_users': 78, 'new_accounts': newAccounts, 'reply_rate': 100,
  },
  'previous': {
    'deals': dealsBefore, 'new_listings': 86, 'conversations': 54, 'active_users': 67, 'new_accounts': 9,
  },
  'totals': {'active_listings': 258, 'stale_listings': 122, 'reports_open': 4, 'listings': 397},
  'funnel': {'listed': 203, 'asked': 111},
  'provinces': [
    {'name': 'Thành phố Hồ Chí Minh', 'listings': 84},
  ],
  'categories': [
    {'name': 'Thời trang', 'listings': 225, 'asked': 126},
    {'name': 'Nội thất', 'listings': 20, 'asked': 11},
    {'name': 'Cho tặng', 'listings': 8, 'asked': 6},
  ],
  'cohorts': [],
};

void main() {
  test('Numbers are written the Vietnamese way', () {
    expect(countText(1234567), '1.234.567');
    expect(countText(0), '0');
    expect(moneyShort(35350000), '35,4 tr');
    expect(moneyShort(1250000000), '1,25 tỷ');
    expect(moneyShort(250000), '250k');
    expect(moneyShort(900), '900');
    expect(ratioText(1, 3), '33%');
    expect(ratioText(5, 0), '—');
    expect(hoursText(26.5), '26,5 giờ');
    expect(hoursText(0.5), '30 phút');
    expect(hoursText(72), '3 ngày');
    expect(hoursText(null), '—');
    expect(shortDay('2026-12-21'), '21/12');
  });

  test('Change against the previous period', () {
    expect(pctChange(150, 100), 50);
    expect(pctChange(50, 100), -50);
    expect(pctChange(3, 0), isNull);
    expect(pctText(50), '+50%');
    expect(pctText(-4.26), '-4,3%');
    expect(pctText(null), 'mới');
  });

  test('Meeting points pick the biggest moves and the problems', () {
    final items = reportInsights(sample());
    final titles = items.map((i) => i.title).toList();
    expect(items.length, lessThanOrEqualTo(6));
    expect(titles, contains('Không có tài khoản mới trong 30 ngày qua'));
    expect(titles, contains(startsWith('Giao dịch hoàn tất tăng')));
    expect(titles, contains('4 báo cáo vi phạm chưa xử lý'));
    expect(items.firstWhere((i) => i.title.startsWith('Giao dịch')).tone, InsightTone.good);
  });

  test('A drop in deals is flagged as a warning', () {
    final items = reportInsights(sample(dealsNow: 10, dealsBefore: 40, newAccounts: 5));
    final drop = items.firstWhere((i) => i.title.startsWith('Giao dịch hoàn tất giảm'));
    expect(drop.tone, InsightTone.warn);
    expect(items.any((i) => i.title.startsWith('Không có tài khoản mới')), isFalse);
  });

  test('Headline sums up the period', () {
    expect(reportHeadline(sample()),
      '30 ngày qua: 203 tin mới, 137 cuộc chat hỏi mua, 44 giao dịch hoàn tất (35,4 tr), +52% so với kỳ trước.');
    expect(reportHeadline(sample(dealsNow: 0)), contains('chưa có giao dịch hoàn tất nào'));
  });

  test('Empty report does not crash', () {
    expect(reportInsights(<String, dynamic>{}), isEmpty);
    expect(reportHeadline(<String, dynamic>{}), contains('0 tin mới'));
  });

  test('Custom date range reads as from–to', () {
    final r = {...sample(), 'custom': true, 'from': '2026-12-01', 'to': '2026-12-15'};
    expect(periodText(r), 'từ 1/12 đến 15/12');
    expect(reportHeadline(r), startsWith('Từ 1/12 đến 15/12: 203 tin mới'));
    expect(periodText(sample()), '30 ngày qua');
  });

  test('Quick ranges follow the Vietnamese calendar, weeks start on Monday', () {
    final today = DateTime(2026, 12, 22); // thứ Ba
    String r(String k) { final (a, b) = quickRange(k, today); return '${isoDay(a)}..${isoDay(b)}'; }
    expect(r('today'), '2026-12-22..2026-12-22');
    expect(r('yesterday'), '2026-12-21..2026-12-21');
    expect(r('this_week'), '2026-12-21..2026-12-22');
    expect(r('last_week'), '2026-12-14..2026-12-20');
    expect(r('this_month'), '2026-12-01..2026-12-22');
    expect(r('last_month'), '2026-11-01..2026-11-30');
    expect(r('this_year'), '2026-01-01..2026-12-22');
    final (a, b) = quickRange('last_month', DateTime(2027, 1, 5));
    expect('${isoDay(a)}..${isoDay(b)}', '2026-12-01..2026-12-31');
    expect(vietnamToday(DateTime.utc(2026, 12, 21, 18)), DateTime(2026, 12, 22));
  });
}
