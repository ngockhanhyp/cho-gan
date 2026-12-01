import 'dart:ui' show PointerDeviceKind;

import 'package:cho_gan/cloud_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const incoming = 'Đèn vẫn sáng tốt. Bạn muốn ghé xem lúc nào?';

  testWidgets(
    'Mobile chat reveals options on selection and keeps suggestions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: Chat.preview()));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Thao tác tin nhắn'), findsNothing);
      await tester.tap(find.text(incoming));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Thao tác tin nhắn'));
      await tester.pumpAndSettle();
      expect(find.text('Trả lời'), findsOneWidget);
      await tester.tap(find.text('Trả lời'));
      await tester.pumpAndSettle();

      final suggestion = find.descendant(
        of: find.byType(ActionChip),
        matching: find.text('Món này còn không bạn?'),
      );
      await tester.tap(suggestion);
      await tester.pumpAndSettle();
      final editor = tester.widget<TextField>(find.byType(TextField));
      expect(editor.controller!.text, 'Món này còn không bạn?');
      expect(suggestion, findsOneWidget);
      expect(find.byTooltip('Tin nhắn gợi ý'), findsNothing);
    },
  );

  testWidgets('Heart toggles and desktop hover offers other reactions', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Chat.preview()));
    await tester.pumpAndSettle();

    final buttons = find.byIcon(Icons.favorite_border);
    final heart = buttons.last;
    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(find.text('❤️'), findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(buttons.first));
    await tester.pumpAndSettle();
    final laugh = find.byTooltip('Vui');
    expect(laugh, findsOneWidget);
    await mouse.moveTo(tester.getCenter(laugh));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tap(laugh);
    await tester.pumpAndSettle();
    expect(find.text('😂'), findsOneWidget);
  });
}
