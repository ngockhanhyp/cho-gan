import 'package:cho_gan/passy_admin.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Drill-down asks the server with the report range and filters', () {
    const d = ReportDrill('catalog', 'Giá', '2026-12-01', '2026-12-15',
        includeTeam: true, category: 'Sách', minPrice: 100000, maxPrice: 299999);
    expect(d.params, {
      'p_metric': 'catalog', 'p_from': '2026-12-01', 'p_to': '2026-12-15', 'p_include_team': true,
      'p_category': 'Sách', 'p_min_price': 100000, 'p_max_price': 299999,
    });
    const plain = ReportDrill('deals', 'Giao dịch', '2026-12-22', '2026-12-22');
    expect(plain.params.containsKey('p_category'), isFalse);
    expect(plain.params['p_include_team'], isFalse);
  });
}
