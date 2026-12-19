import 'package:cho_gan/cloud_app.dart';
import 'package:cho_gan/passy_consignment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Consignment commission uses the agreed tiers and caps each item', () {
    expect(consignmentCommission(50000), 18000);
    expect(consignmentCommission(59999), 18000);
    expect(consignmentCommission(60000), 28000);
    expect(consignmentCommission(130000), 28000);
    expect(consignmentCommission(130001), 32500);
    expect(consignmentCommission(1799996), 449999);
    expect(consignmentCommission(1800000), 450000);
    expect(consignmentCommission(3000000), 450000);
  });
}
