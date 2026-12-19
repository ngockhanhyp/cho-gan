import 'package:cho_gan/cloud_app.dart';
import 'package:cho_gan/passy_consignment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Sample consignment goes from review to recorded payout', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(600, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(home: ConsignmentRequestPage.preview()),
    );

    Future<void> press(String text) async {
      final control = find.text(text).last;
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    Future<void> enter(String label, String value) async {
      final field = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == label,
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
      await tester.pumpAndSettle();
    }

    expect(find.text('Gửi đề xuất giá và phí'), findsNothing);
    await press('Phê duyệt');
    await press('Xác nhận');
    await press('Xác nhận nhận đồ');
    await enter('Ghi chú gửi khách', 'Đèn và dây nguồn đã đến kho.');
    await press('Xác nhận');
    await press('Đăng bán trên Passy');
    await press('Xác nhận');
    await press('Ghi nhận đã bán');
    await enter('Chi phí người gửi đã đồng ý (đ)', '40000');
    await enter('Mã chứng từ thu tiền', 'THU-010');
    await enter(
      'Ghi chú chi phí và mã chứng từ chi',
      'Chi vận chuyển CHI-010.',
    );
    await press('Xác nhận');
    expect(find.textContaining('2.510.000'), findsWidgets);
    await press('Xác nhận đã chuyển tiền');
    await enter('Mã giao dịch chi trả', 'CK-010');
    await press('Xác nhận');
    expect(find.text('Còn phải trả người gửi'), findsNothing);
    expect(find.text('Chứng từ chi trả'), findsOneWidget);
  });
}
