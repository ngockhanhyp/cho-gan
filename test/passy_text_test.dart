import 'package:cho_gan/passy_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Search ignores case and Vietnamese tone marks', () {
    expect(passyFold('Bàn GỖ Đẹp'), 'ban go dep');
    expect(passyMatches('Bàn gỗ số 1', 'ban go'), isTrue);
    expect(passyMatches('Bàn gỗ số 1', 'BÀN GỖ'), isTrue);
    expect(passyMatches('Áo khoác', 'quan'), isFalse);
    expect(passyMatches('Anything', '  '), isTrue);
    // Decomposed input (base letter plus combining marks).
    expect(passyFold('Ba\u0300n go\u0302\u0303'), 'ban go');
  });
}
