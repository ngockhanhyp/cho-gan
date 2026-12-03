import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cho_gan/cloud_app.dart';

void main() {
  Completer<void>? remainingListings;
  Map<String, dynamic> listing(int index) => {
    'id': 'fixture-$index',
    'title': 'Món mẫu $index',
    'status': 'available',
    'category': 'Sách',
    'area': 'Hà Nội',
    'price': 15000,
    'created_at': DateTime.utc(
      2026,
      1,
      4,
    ).subtract(Duration(minutes: index)).toIso8601String(),
  };
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'passy.intro.v1.welcome': true});
    await Supabase.initialize(
      url: 'https://test.supabase.co',
      publishableKey: 'test-public-key',
      httpClient: MockClient((request) async {
        var rows = <Map<String, dynamic>>[];
        if (remainingListings case final pending?) {
          if (request.url.path.endsWith('/listings')) {
            if (request.url.queryParameters['limit'] == '24') {
              rows = List.generate(24, listing);
            } else if (request.url.queryParameters['offset'] == '24') {
              await pending.future;
              rows = [listing(24)];
            }
          }
        }
        return http.Response(
          jsonEncode(rows),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });
  test('Vietnamese money formatting', () {
    expect(money(0), 'Cho tặng');
    expect(money(1250000), '1.250.000 đ');
  });
  testWidgets('Mobile feed loads and posting requires login', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const ChoGan());
    await t.pumpAndSettle();
    expect(
      find.text('Chưa có món nào ở đây'),
      findsOneWidget,
      reason: t
          .widgetList<Text>(find.byType(Text))
          .map((x) => x.data)
          .join(' | '),
    );
    expect(t.takeException(), isNull);
    await t.tap(find.text('Đăng tin'));
    await t.pumpAndSettle();
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Mật khẩu'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await t.pumpAndSettle();
    expect(find.text('Nhập email hợp lệ'), findsOneWidget);
    expect(find.text('Ít nhất 8 ký tự'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Community join requires account and mobile layout fits', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const ChoGan());
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Cộng đồng'),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Nhập mã mời'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Nhập mã mời'));
    await t.pumpAndSettle();
    expect(find.text('Email'), findsOneWidget);
  });
  testWidgets(
    'Mobile feed shows the first batch while the next batch is pending',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final gate = remainingListings = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
        remainingListings = null;
      });

      await t.pumpWidget(const ChoGan());
      await t.pumpAndSettle();
      expect(find.text('24 món'), findsOneWidget);
      final feed = t.widget<CustomScrollView>(
        find.byType(CustomScrollView).first,
      );
      final controller = feed.controller!;
      final firstProduct = find.text('Món mẫu 0');
      for (
        var offset = 0.0;
        firstProduct.evaluate().isEmpty && offset < 1500;
        offset += 80
      ) {
        controller.jumpTo(
          offset.clamp(0, controller.position.maxScrollExtent).toDouble(),
        );
        await t.pump();
      }
      expect(
        find.descendant(
          of: find.byType(SliverMainAxisGroup),
          matching: find.byType(SliverGrid),
        ),
        findsOneWidget,
      );
      expect(find.text('Món mẫu 0'), findsOneWidget);
      expect(find.text('Món mẫu 23'), findsNothing);

      gate.complete();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Invalid listing link has a readable fallback', (t) async {
    await t.pumpWidget(const MaterialApp(home: ListingLink(id: 'missing')));
    await t.pumpAndSettle();
    expect(
      find.text('Tin không còn hiển thị hoặc liên kết không hợp lệ.'),
      findsOneWidget,
    );
  });
}
