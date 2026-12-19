import 'package:cho_gan/cloud_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('New account defaults to approximate and only an opt-in is exact', () {
    expect(exactPickupPreference(null), isFalse);
    expect(exactPickupPreference({'passy_places': []}), isFalse);
    expect(exactPickupPreference({'passy_stage_exact_pickup': false}), isFalse);
    expect(exactPickupPreference({'passy_stage_exact_pickup': true}), isTrue);
  });
  for (final width in [320, 1100]) {
    testWidgets('Privacy page persists changes at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width.toDouble(), 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var saved = true;
      var offline = false;
      var deleted = false;
      Widget page() => MaterialApp(
        home: AccountPrivacyPage(
          key: UniqueKey(),
          load: () async => saved,
          save: (value) async {
            if (offline) throw StateError('Offline');
            saved = value;
          },
          clearCenters: () async {},
          removeSellerPin: () async {},
          manageListings: () {},
          deleteAccount: () => deleted = true,
        ),
      );
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      final toggle = find.byType(SwitchListTile);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(saved, isFalse);
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.textContaining('200 m'), findsOneWidget);
      offline = true;
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      await tester.scrollUntilVisible(find.text('Xóa tài khoản'), 200);
      expect(deleted, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
