import 'package:cho_gan/listing_url.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = 'a1b2c3d4-578a-4abc-8345-0123456789ab';

  test('listing URL is stable and isolated from staging and legacy links', () {
    expect(listingRoute(id.toUpperCase()), '/do/$id/');
    expect(listingRouteKey('/do/$id/'), id);
    expect(listingRouteKey('/do/$id'), id);
    expect(listingRouteKey('/do/den-ban-go-a1b2c3d4/'), 'a1b2c3d4');
    expect(listingRouteKey('/listing/$id'), id);
    expect(listingRouteKey('/do/danh-muc/khong-hop-le/'), isNull);
    expect(
      publicListingUrl(Uri.parse('https://passy.id.vn/test/?app=1'), id).path,
      '/test/do/$id/',
    );
    expect(
      publicListingUrl(Uri.parse('https://passy.id.vn/?app=1'), id).toString(),
      'https://passy.id.vn/do/$id/',
    );
  });
}
