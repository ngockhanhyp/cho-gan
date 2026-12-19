import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cho_gan/cloud_app.dart';
import 'package:cho_gan/passy_donation.dart';

void main() {
  testWidgets('Donation preview records a reviewed request and its handover', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: const DonationPage(preview: true, registerOnOpen: true),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tapText(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text('Bước 1/3 · Hiện vật'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'Hai ba lô còn tốt',
    );
    await tapText('Tiếp tục');
    expect(find.text('Bước 2/3 · Liên hệ'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField).at(0),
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
      ('Đã duyệt · Chờ Passy nhận đồ', 'Hẹn thứ Hai ở điểm tiếp nhận'),
      ('Passy đã nhận · Chờ đợt phù hợp', 'Đã nhận đủ hai ba lô'),
      ('Đã gửi đi tình nguyện', 'Hai ba lô đã rời điểm tập kết'),
      (
        'Đã chuyển đến nơi tiếp nhận',
        'Đã bàn giao hai ba lô tại điểm tiếp nhận',
      ),
    ]) {
      await tapText('Hai ba lô còn tốt');
      await tapText(status);
      if (status == 'Đã gửi đi tình nguyện') {
        await tapText('Đồ dùng cho một góc học tập · Điểm tiếp nhận minh họa');
        await tapText('OK');
        await tapText('OK');
      }
      if (status == 'Đã chuyển đến nơi tiếp nhận') {
        await tapText('OK');
      }
      await tester.enterText(find.byType(TextFormField), note);
      await tapText('Xác nhận');
    }

    await tapText('Vai người đóng góp');
    await tapText('Hai ba lô còn tốt');
    expect(find.text('Lịch sử tiếp nhận'), findsOneWidget);
    expect(find.textContaining('Ngày đến dự kiến'), findsOneWidget);
    expect(find.textContaining('Hẹn thứ Hai ở điểm tiếp nhận'), findsOneWidget);
    expect(find.textContaining('Đã bàn giao hai ba lô'), findsOneWidget);
    expect(find.textContaining('Ngày bàn giao thực tế'), findsWidgets);
    expect(find.text('Hủy đăng ký'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
