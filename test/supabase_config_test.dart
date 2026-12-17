import 'package:cho_gan/supabase_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android uses the URL and key of the selected project together', () {
    expect(projectForBuild(staging: true), (url: stagingUrl, key: stagingKey));
    expect(projectForBuild(staging: false), productionProject);
    expect((
      url: passySupabaseUrl,
      key: passySupabasePublishableKey,
    ), stagingBuild ? stagingProject : productionProject);
    expect(supabaseForWeb(Uri.parse('/test/')), stagingProject);
    expect(
      projectForBuild(staging: true, webUri: Uri.parse('/')),
      stagingProject,
    );
  });

  test('Passy test installation uses a separate Supabase project', () {
    for (final path in ['/test', '/test/', '/test/do/id/', '/test/?code=x']) {
      expect(projectForBuild(staging: false, webUri: Uri.parse(path)), (
        url: stagingUrl,
        key: stagingKey,
      ));
    }
    for (final path in ['/', '/testing/', '/do/test/', '/?next=/test/']) {
      expect(projectForBuild(staging: false, webUri: Uri.parse(path)), (
        url: productionUrl,
        key: productionKey,
      ));
    }
    expect(stagingUrl, isNot(productionUrl));
    expect(stagingKey, isNot(productionKey));
  });
}
