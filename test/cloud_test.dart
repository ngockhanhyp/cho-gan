import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cho_gan/cloud_app.dart';

void main() {
  Completer<void>? remainingListings;
  int nearbyRequests = 0;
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
  Future<void> revealInFeed(WidgetTester tester, Finder target) async {
    final feed = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView).first,
    );
    final scroll = feed.controller!;
    for (
      var offset = 0.0;
      target.hitTestable().evaluate().isEmpty && offset < 1600;
      offset += 70
    ) {
      scroll.jumpTo(
        offset.clamp(0, scroll.position.maxScrollExtent).toDouble(),
      );
      await tester.pump();
    }
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'passy.intro.v1.welcome': true});
    await Supabase.initialize(
      url: 'https://test.supabase.co',
      publishableKey: 'test-public-key',
      httpClient: MockClient((request) async {
        var rows = <Map<String, dynamic>>[];
        if (request.url.path.endsWith('/listings') &&
            request.url.queryParametersAll['pickup_lat']?.length == 2) {
          nearbyRequests++;
          double midpoint(String field) {
            final edges = request.url.queryParametersAll[field]!;
            return edges
                    .map((s) => double.parse(s.substring(4)))
                    .reduce((a, b) => a + b) /
                2;
          }

          rows = [
            {
              ...listing(98),
              'pickup_lat': midpoint('pickup_lat'),
              'pickup_lng': midpoint('pickup_lng'),
            },
            {...listing(99), 'pickup_lat': 0.0, 'pickup_lng': 0.0},
          ];
        }
        if (remainingListings case final pending?) {
          // The feed asks the market_feed function for pages: a quick first
          // page of 24, then the rest of the page after the last row.
          if (request.url.path.endsWith('/rpc/market_feed')) {
            final params = jsonDecode(request.body) as Map<String, dynamic>;
            if (params['before_at'] == null && params['page_size'] == 24) {
              rows = List.generate(24, listing);
            } else if (params['before_at'] != null) {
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
    await revealInFeed(t, find.text('Chưa có món nào ở đây'));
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
      await revealInFeed(t, find.text('24 món'));
      expect(find.text('24 món'), findsOneWidget);
      await revealInFeed(t, find.text('Món mẫu 0'));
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

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'Marketplace switches between lazy grid and list at $width px',
      (t) async {
        t.view.physicalSize = Size(width, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        remainingListings = Completer<void>()..complete();
        addTearDown(() => remainingListings = null);

        final productGrid = find.byWidgetPredicate(
          (widget) =>
              widget is SliverGrid &&
              widget.delegate is SliverChildBuilderDelegate,
        );
        await t.pumpWidget(const ChoGan());
        await t.pumpAndSettle();
        final mode = find.byTooltip('Kiểu hiển thị');
        await revealInFeed(t, find.text('Món mẫu 0'));
        expect(mode.hitTestable(), findsOneWidget);
        expect(productGrid, findsOneWidget);
        await t.tap(mode);
        await t.pumpAndSettle();
        expect(productGrid, findsNothing);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is SliverList &&
                widget.delegate is SliverChildBuilderDelegate,
          ),
          findsOneWidget,
        );
        expect(
          (await SharedPreferences.getInstance()).getBool(
            'passy.market.list-view',
          ),
          isTrue,
        );

        await t.tap(mode);
        await t.pumpAndSettle();
        expect(productGrid, findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('Opening and moving the map only searches after confirmation', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const ChoGan());
    await t.pumpAndSettle();
    final openMap = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Mở bản đồ',
    );
    await revealInFeed(t, openMap);
    await t.tap(openMap);
    await t.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'Tìm món đồ quanh đây',
      ),
      findsOneWidget,
    );
    final query = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == 'Tìm món đồ quanh đây',
    );
    await t.enterText(query, 'cau giay');
    await t.pumpAndSettle();
    expect(find.text('Cầu Giấy · Hà Nội'), findsOneWidget);
    await t.enterText(query, '');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    final searchArea = find.text('Tìm trong khu vực này');
    expect(searchArea, findsNothing);
    final before = nearbyRequests;
    await t.drag(find.byType(FlutterMap).last, const Offset(-130, 20));
    await t.pumpAndSettle();
    expect(searchArea, findsOneWidget);
    expect(nearbyRequests, before);
    await t.tap(searchArea);
    await t.pumpAndSettle();
    expect(nearbyRequests, before + 1);
    expect(find.text('Món mẫu 98'), findsOneWidget);
    expect(find.text('Món mẫu 99'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Deleted listing details are read only', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Detail(
          item: {
            ...listing(0),
            'owner_id': 'seller',
            'status': 'hidden',
            'description': 'Mô tả của tin đã xóa',
            'image_path': '',
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    final description = find.text('Mô tả của tin đã xóa');
    await t.scrollUntilVisible(
      description,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(description, findsOneWidget);
    expect(find.byTooltip('Xóa bài'), findsNothing);
    expect(find.byTooltip('Báo cáo tin'), findsNothing);
    expect(find.byTooltip('Sao chép liên kết'), findsNothing);
    expect(find.text('Chỉnh sửa tin'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Homepage keyword suggestion runs the marketplace search', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const ChoGan());
    await t.pumpAndSettle();
    final keyword = find.widgetWithText(ActionChip, 'Bàn học');
    await revealInFeed(t, keyword);
    await t.tap(keyword);
    await t.pumpAndSettle();
    expect(find.text('Kết quả cho “Bàn học”'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Invalid listing link has a readable fallback', (t) async {
    await t.pumpWidget(const MaterialApp(home: ListingLink(id: 'missing')));
    await t.pumpAndSettle();
    expect(
      find.text('Tin không còn hiển thị hoặc liên kết không hợp lệ.'),
      findsOneWidget,
    );
  });

  test('staff summary derives admin access from granular permissions', () {
    const none = StaffSummary();
    expect(none.isStaff, isFalse);
    expect(none.canAdmin, isFalse);
    const reporter = StaffSummary(permissions: {'reports.handle'});
    expect(reporter.isStaff, isTrue);
    expect(reporter.canAdmin, isFalse);
    expect(reporter.can('reports.handle'), isTrue);
    expect(reporter.can('data.export'), isFalse);
    const exporter = StaffSummary(permissions: {'data.export'});
    expect(exporter.canAdmin, isTrue);
    const owner = StaffSummary(owner: true);
    expect(owner.can('staff.manage'), isTrue);
    expect(owner.canAdmin, isTrue);
  });
}
