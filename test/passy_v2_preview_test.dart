import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cho_gan/passy_v2_preview.dart';

void main() {
  testWidgets('home search filters sample listings', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const PassyV2Preview());
    expect(find.text('Đồ hay quanh bạn'), findsOneWidget);
    expect(find.text('6 tin mẫu'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'xe đạp');
    await tester.pumpAndSettle();
    expect(find.text('Xe đạp thành phố'), findsOneWidget);
    expect(find.text('1 tin mẫu'), findsOneWidget);
    expect(find.text('Bàn học gỗ nhỏ'), findsNothing);
  });

  testWidgets('posting preview does not persist data', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const PassyV2Preview());
    await tester.tap(find.text('Đăng tin').first);
    await tester.pumpAndSettle();
    expect(find.text('Chỉ hiển thị vị trí gần đúng'), findsOneWidget);
    final toggle = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(toggle.value, isTrue);
    await tester.tap(find.text('Xem thử thao tác đăng tin'));
    await tester.pump();
    expect(find.text('Đây là bản xem trước. Chưa đăng dữ liệu lên Passy.'), findsOneWidget);
  });
}
