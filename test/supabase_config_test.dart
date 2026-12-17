import 'package:cho_gan/supabase_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Passy test installation uses a separate Supabase project', () {
    for (final path in ['/test', '/test/', '/test/do/id/', '/test/?code=x']) {
      expect(supabaseForWeb(Uri.parse(path)), (
        url: stagingUrl,
        key: stagingKey,
      ));
    }
    for (final path in ['/', '/testing/', '/do/test/', '/?next=/test/']) {
      expect(supabaseForWeb(Uri.parse(path)), (
        url: productionUrl,
        key: productionKey,
      ));
    }
    expect(stagingUrl, isNot(productionUrl));
    expect(stagingKey, isNot(productionKey));
  });
}
