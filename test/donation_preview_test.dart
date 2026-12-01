import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cho_gan/cloud_app.dart';

void main() {
  testWidgets('Donation preview records a reviewed request and its handover', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(theme: appTheme(), home: const DonationPage(preview: true)),
    );
    await tester.pumpAndSettle();

    Future<void> tapText(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tapText('Đăng ký hiện vật');
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'Hai ba lô còn tốt',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'demo@example.test',
    );
    await tapText('Kiểm tra đăng ký');
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Gửi đăng ký'),
          )
          .onPressed,
      isNull,
    );
    await tapText('Tôi đồng ý với nguyên tắc tiếp nhận.');
    await tapText('Gửi đăng ký');
    expect(find.text('Đã gửi đăng ký'), findsWidgets);

    await tapText('Vai điều phối');
    for (final (status, note) in [
      ('Đã duyệt · Chờ bàn giao', 'Hẹn thứ Hai ở điểm tiếp nhận'),
      ('Passy đã nhận hiện vật', 'Đã nhận đủ hai ba lô'),
      (
        'Đã chuyển đến nơi tiếp nhận',
        'Đã bàn giao hai ba lô tại điểm tiếp nhận',
      ),
    ]) {
      await tapText('Hai ba lô còn tốt');
      await tapText(status);
      await tester.enterText(find.byType(TextFormField), note);
      await tapText('Xác nhận');
    }

    await tapText('Vai người đóng góp');
    await tapText('Hai ba lô còn tốt');
    expect(find.text('Lịch sử tiếp nhận'), findsOneWidget);
    expect(find.textContaining('Đã bàn giao hai ba lô'), findsOneWidget);
    expect(find.text('Hủy đăng ký'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
