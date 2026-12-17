import 'package:cho_gan/cloud_app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const a = LatLng(21.02345678, 105.79876543);
  test(
    'public overlay preserves the marketplace grid and reads full precision',
    () {
      final row = publicPin(a);
      expect(stageListingPin(row), listingPin(row));
      row['_stagePin'] = {'lat': a.latitude, 'lng': a.longitude};
      expect(stageListingPin(row), a);
      expect(listingPin(row), const LatLng(21.02, 105.80));
    },
  );
  test('zoom splits nearby addresses and preserves identical pins', () {
    const b = LatLng(21.024567, 105.798765);
    const points = [a, a, b];
    expect(trialClusters(points, (_) => Offset.zero).values.single, [0, 1, 2]);
    expect(trialClusters(points, (p) => Offset(p.latitude * 100000, 0)), {
      a: [0, 1],
      b: [2],
    });
  });
}
