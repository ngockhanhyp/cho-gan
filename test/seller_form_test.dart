import 'dart:convert';

import 'package:cho_gan/cloud_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const seller = '11111111-1111-4111-8111-111111111111';
  final row = <String, dynamic>{
    'id': 'test-listing',
    'owner_id': seller,
    'title': 'Bàn học',
    'description': 'Tình trạng: Mới\n\nBàn học gỗ tự nhiên',
    'area': 'Hà Nội',
    'price': 150000,
    'category': 'Nội thất',
    'status': 'available',
    'accepts_offers': true,
    'additional_image_paths': ['$seller/123-1.jpg'],
    'image_path': '$seller/123-0.jpg',
    'video_path': '$seller/789.mp4',
    'pickup_lat': 21.02,
    'pickup_lng': 105.80,
    'moderated': false,
  };
  Map? patch;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://test.supabase.co',
      publishableKey: 'test-public-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        Object body = [];
        if (r.url.path.endsWith('/token')) {
          body = {
            'access_token': 'test',
            'token_type': 'bearer',
            'expires_in': 3600,
            'refresh_token': 'test',
            'user': {
              'id': seller,
              'aud': 'authenticated',
              'app_metadata': {},
              'user_metadata': {},
            },
          };
        }
        if (r.url.path.endsWith('/listings')) {
          if (r.method == 'PATCH') {
            patch = jsonDecode(r.body);
            body = {'id': row['id']};
          } else {
            body = [row];
          }
        }
        return http.Response(
          jsonEncode(body),
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await Supabase.instance.client.auth.signInWithPassword(
      email: 'seller@example.invalid',
      password: 'fixture',
    );
  });
  test('Seller patch ignores protected and unchanged fields', () {
    expect(
      sellerListingChanges(row, {
        ...row,
        'additional_image_paths': ['$seller/123-1.jpg'],
        'owner_id': 'other',
        'status': 'sold',
        'moderated': true,
        'price': 42,
      }),
      {'price': 42},
    );
    expect(splitListingDescription(row['description']), (
      condition: 'Mới',
      body: 'Bàn học gỗ tự nhiên',
    ));
    expect(isVideoCover('123-video-cover-feed-v1.webp'), isTrue);
  });
  for (final size in [const Size(360, 800), const Size(1100, 920)]) {
    testWidgets('Seller can edit title and remove video at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      patch = null;
      await t.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SellerEditor(item: {'id': row['id']}),
                  ),
                ),
                child: const Text('Mở'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.byType(Compose), findsOneWidget);
      expect(find.text('Bàn học'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).first, 'Bàn học mới');
      if (size.width > 500) {
        await t.tap(find.byTooltip('Xóa video đã chọn'));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Lưu thay đổi'));
      await t.pumpAndSettle();
      expect(patch, {
        'title': 'Bàn học mới',
        if (size.width > 500) 'video_path': null,
      });
      expect(find.text('Mở'), findsOneWidget);
    });
  }
}
