import 'dart:convert';
import 'dart:math';

import 'package:cho_gan/cloud_app.dart';
import 'package:cho_gan/zalo_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://test.supabase.co',
      publishableKey: 'test-public-key',
      httpClient: MockClient(
        (request) async => http.Response('[]', 200, headers: {'content-type': 'application/json'}),
      ),
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  test('PKCE challenge is base64url SHA-256 without padding', () {
    expect(
      zaloCodeChallenge('dBjftJeZ4CVP-mJ92K9qQ2SXaw4jtlNMKg7FVQXSC1M'),
      '136RjN53tHfIpYRDWzB9iV740AldoTpyn-F4X8HjIgQ',
    );
    final token = zaloRandomToken(Random(1));
    expect(token, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    expect(zaloRandomToken(), isNot(zaloRandomToken()));
  });

  test('Callback page follows the web install; Android uses the matching site', () {
    expect(
      zaloCallbackUrl(web: true, base: Uri.parse('https://passy.id.vn/test/do/abc?x=1'), staging: false),
      'https://passy.id.vn/test/zalo-callback.html',
    );
    expect(
      zaloCallbackUrl(web: true, base: Uri.parse('https://passy.id.vn/?code=1'), staging: false),
      'https://passy.id.vn/zalo-callback.html',
    );
    expect(
      zaloCallbackUrl(web: false, base: Uri.parse('https://x/'), staging: true),
      'https://passy.id.vn/test/zalo-callback.html',
    );
    expect(
      zaloCallbackUrl(web: false, base: Uri.parse('https://x/'), staging: false),
      'https://passy.id.vn/zalo-callback.html',
    );
    final url = zaloPermissionUrl(
      appId: '123456789', redirectUri: 'https://passy.id.vn/zalo-callback.html',
      codeChallenge: 'abc', state: 'wstate',
    );
    expect(url.host, 'oauth.zaloapp.com');
    expect(url.path, '/v4/permission');
    expect(url.queryParameters['redirect_uri'], 'https://passy.id.vn/zalo-callback.html');
    expect(url.queryParameters.containsKey('code_verifier'), false);
  });

  test('App links only accept the Zalo return on the Passy scheme', () {
    final ok = ZaloReturn.fromAppLink(Uri.parse('vn.passy.app://login-callback/?zalo=1&code=c1&state=a123'));
    expect(ok?.code, 'c1');
    expect(ok?.state, 'a123');
    expect(ZaloReturn.fromAppLink(Uri.parse('vn.passy.app://login-callback/?code=c1&state=a123')), isNull);
    expect(ZaloReturn.fromAppLink(Uri.parse('https://evil.example/?zalo=1&code=c&state=a1')), isNull);
    expect(ZaloReturn.fromParameters({'code': 'c'}), isNull);
  });

  test('App id is used only when the function says Zalo is enabled', () async {
    Future<String?> lookup(Object body, [int status = 200]) {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/functions/v1/zalo-auth');
        return http.Response(jsonEncode(body), status);
      });
      return fetchZaloAppId(client: client);
    }

    expect(await lookup({'enabled': true, 'app_id': '1234567890'}), '1234567890');
    expect(await lookup({'enabled': false}), isNull);
    expect(await lookup({'enabled': true, 'app_id': 'javascript:1'}), isNull);
    expect(await lookup({'enabled': true, 'app_id': '1234567890'}, 503), isNull);
  });

  group('completing a Zalo sign-in', () {
    Future<SharedPreferences> started({String state = 'wSTATE', DateTime? at}) async {
      SharedPreferences.setMockInitialValues({
        'passy_zalo_state': state,
        'passy_zalo_verifier': 'v' * 60,
        'passy_zalo_started': (at ?? DateTime.now()).millisecondsSinceEpoch,
      });
      return SharedPreferences.getInstance();
    }

    test('a callback this browser did not start is refused before any request', () async {
      final prefs = await started();
      var calls = 0;
      final client = MockClient((_) async { calls++; return http.Response('{}', 200); });
      await expectLater(
        completePassyZaloSignIn(const ZaloReturn(code: 'c', state: 'wOTHER'), client: client, preferences: prefs),
        throwsA(isA<AuthException>().having((e) => e.message, 'message', 'zalo_state_mismatch')),
      );
      expect(calls, 0);
      expect(prefs.getString('passy_zalo_verifier'), isNull, reason: 'one attempt per start');
    });

    test('old attempts and cancelled attempts never reach the server', () async {
      var calls = 0;
      final client = MockClient((_) async { calls++; return http.Response('{}', 200); });
      var prefs = await started(at: DateTime.now().subtract(const Duration(minutes: 30)));
      await expectLater(
        completePassyZaloSignIn(const ZaloReturn(code: 'c', state: 'wSTATE'), client: client, preferences: prefs),
        throwsA(isA<AuthException>().having((e) => e.message, 'message', 'zalo_expired')),
      );
      prefs = await started();
      await expectLater(
        completePassyZaloSignIn(const ZaloReturn(state: 'wSTATE', error: 'denied'), client: client, preferences: prefs),
        throwsA(isA<AuthException>().having((e) => e.message, 'message', 'access_denied')),
      );
      expect(calls, 0);
    });

    test('server errors are shown in plain words without raw details', () async {
      final prefs = await started();
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map;
        expect(body['code'], 'c');
        expect(body['code_verifier'], 'v' * 60);
        return http.Response(jsonEncode({'error': 'too_many_attempts'}), 429);
      });
      try {
        await completePassyZaloSignIn(const ZaloReturn(code: 'c', state: 'wSTATE'), client: client, preferences: prefs);
        fail('should throw');
      } catch (error) {
        expect(zaloAuthErrorMessage(error), contains('10 phút'));
      }
      expect(zaloAuthErrorMessage(Exception('secret-token')), isNot(contains('secret-token')));
    });
  });

  testWidgets('Zalo button appears only when enabled and launch failure allows retry', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Login(zaloAppId: () async => null)));
    await tester.pump();
    expect(find.byKey(const ValueKey('sign-in-zalo')), findsNothing);

    var launches = 0;
    await tester.pumpWidget(MaterialApp(
      home: Login(
        key: const ValueKey('enabled'),
        zaloAppId: () async => '1234567890',
        zaloSignIn: () async { launches++; return false; },
      ),
    ));
    await tester.pump();
    final button = find.byKey(const ValueKey('sign-in-zalo'));
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(launches, 1);
    expect(find.textContaining('Không mở được trang đăng nhập Zalo'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
  });
}
