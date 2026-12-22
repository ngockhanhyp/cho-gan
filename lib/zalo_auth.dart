import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:app_links/app_links.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'listing_url.dart';
import 'supabase_config.dart';

// Đăng nhập bằng Zalo. Supabase Auth không có sẵn Zalo, nên:
// 1. App mở trang cấp quyền Zalo (Social API v4) với PKCE và state ngẫu nhiên.
// 2. Zalo trả về trang tĩnh zalo-callback.html trên passy.id.vn. Trên web trang này
//    cất mã vào localStorage rồi mở lại app; với app Android (state bắt đầu bằng "a")
//    nó mở lại app qua vn.passy.app://login-callback/?zalo=1&code=...&state=...
// 3. App kiểm state, gửi mã cùng code_verifier tới Edge Function zalo-auth, nhận
//    token_hash dùng một lần và đổi thành phiên Supabase bằng verifyOTP.
// Nút Zalo chỉ hiện khi zalo-auth báo đã có ZALO_APP_ID và ZALO_APP_SECRET.

const _stateKey = 'passy_zalo_state';
const _verifierKey = 'passy_zalo_verifier';
const _startedKey = 'passy_zalo_started';
const zaloLoginWindow = Duration(minutes: 15);

String get zaloAuthEndpoint => '$passySupabaseUrl/functions/v1/zalo-auth';

/// Trang nhận kết quả từ Zalo. Phải khai báo đúng địa chỉ này trong Zalo for Developers.
String zaloCallbackUrl({required bool web, required Uri base, required bool staging}) {
  if (web) return '${base.origin}${passyBasePath(base)}zalo-callback.html';
  return staging
      ? 'https://passy.id.vn/test/zalo-callback.html'
      : 'https://passy.id.vn/zalo-callback.html';
}

String zaloRandomToken([Random? random]) {
  final source = random ?? Random.secure();
  final bytes = List<int>.generate(32, (_) => source.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// PKCE S256: base64url(sha256(verifier)) không có dấu "=".
String zaloCodeChallenge(String verifier) =>
    base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

Uri zaloPermissionUrl({
  required String appId,
  required String redirectUri,
  required String codeChallenge,
  required String state,
}) => Uri.https('oauth.zaloapp.com', '/v4/permission', {
  'app_id': appId,
  'redirect_uri': redirectUri,
  'code_challenge': codeChallenge,
  'state': state,
});

Future<String?>? _appIdLookup;

/// Đăng nhập Zalo đang tạm dừng: Zalo chặn gọi hồ sơ từ máy chủ ngoài Việt Nam.
/// Bật lại bằng `--dart-define=PASSY_ZALO_LOGIN=true` khi có máy chủ ở Việt Nam.
const bool zaloLoginEnabled = bool.fromEnvironment('PASSY_ZALO_LOGIN', defaultValue: false);

/// Mã ứng dụng Zalo (công khai) nếu đăng nhập Zalo đã được bật, ngược lại null.
Future<String?> fetchZaloAppId({http.Client? client}) {
  if (client == null && !zaloLoginEnabled) return Future<String?>.value(null);
  if (client == null && _appIdLookup != null) return _appIdLookup!;
  Future<String?> lookup() async {
    final http.Client own = client ?? http.Client();
    try {
      final response = await own
          .get(Uri.parse(zaloAuthEndpoint), headers: {'apikey': passySupabasePublishableKey})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      if (body is! Map || body['enabled'] != true) return null;
      final id = body['app_id'];
      return id is String && RegExp(r'^[0-9]{5,32}$').hasMatch(id) ? id : null;
    } catch (_) {
      return null;
    } finally {
      if (client == null) own.close();
    }
  }
  final result = lookup();
  if (client == null) {
    _appIdLookup = result;
    // Lỗi mạng tạm thời: lần mở trang đăng nhập sau sẽ hỏi lại.
    result.then((id) { if (id == null) _appIdLookup = null; });
  }
  return result;
}

Future<bool> startPassyZaloSignIn({SharedPreferences? preferences}) async {
  final appId = await fetchZaloAppId();
  if (appId == null) throw const AuthException('provider_disabled');
  final prefs = preferences ?? await SharedPreferences.getInstance();
  final state = '${kIsWeb ? 'w' : 'a'}${zaloRandomToken()}';
  final verifier = zaloRandomToken() + zaloRandomToken();
  await prefs.setString(_stateKey, state);
  await prefs.setString(_verifierKey, verifier);
  await prefs.setInt(_startedKey, DateTime.now().millisecondsSinceEpoch);
  final url = zaloPermissionUrl(
    appId: appId,
    redirectUri: zaloCallbackUrl(web: kIsWeb, base: Uri.base, staging: _stagingProject),
    codeChallenge: zaloCodeChallenge(verifier),
    state: state,
  );
  return launchUrl(
    url,
    mode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
    webOnlyWindowName: '_self',
  );
}

bool get _stagingProject => passySupabaseUrl == stagingUrl;

/// Kết quả Zalo gửi về (từ trang zalo-callback.html).
class ZaloReturn {
  final String? code, state, error;
  const ZaloReturn({this.code, this.state, this.error});

  static ZaloReturn? fromParameters(Map<String, String> parameters) {
    final state = parameters['state'];
    if (state == null || state.isEmpty) return null;
    final code = parameters['code'];
    return ZaloReturn(
      code: code == null || code.isEmpty ? null : code,
      state: state,
      error: parameters['error'],
    );
  }

  /// vn.passy.app://login-callback/?zalo=1&code=...&state=...
  static ZaloReturn? fromAppLink(Uri uri) {
    if (uri.scheme != 'vn.passy.app' || uri.host != 'login-callback') return null;
    if (uri.queryParameters['zalo'] != '1') return null;
    return fromParameters(uri.queryParameters);
  }
}

/// Đổi kết quả Zalo thành phiên đăng nhập Passy. Ném AuthException khi không được.
Future<void> completePassyZaloSignIn(
  ZaloReturn result, {
  http.Client? client,
  SharedPreferences? preferences,
  GoTrueClient? auth,
  DateTime? now,
}) async {
  final prefs = preferences ?? await SharedPreferences.getInstance();
  final savedState = prefs.getString(_stateKey);
  final verifier = prefs.getString(_verifierKey);
  final started = prefs.getInt(_startedKey);
  // Mỗi lần bắt đầu chỉ dùng được một lần, kể cả khi lỗi.
  await prefs.remove(_stateKey);
  await prefs.remove(_verifierKey);
  await prefs.remove(_startedKey);

  if (savedState == null || verifier == null || savedState != result.state) {
    throw const AuthException('zalo_state_mismatch');
  }
  final elapsed = (now ?? DateTime.now()).millisecondsSinceEpoch - (started ?? 0);
  if (elapsed < 0 || elapsed > zaloLoginWindow.inMilliseconds) {
    throw const AuthException('zalo_expired');
  }
  if (result.code == null) throw const AuthException('access_denied');

  final http.Client own = client ?? http.Client();
  final http.Response response;
  try {
    response = await own
        .post(
          Uri.parse(zaloAuthEndpoint),
          headers: {'content-type': 'application/json', 'apikey': passySupabasePublishableKey},
          body: jsonEncode({'code': result.code, 'code_verifier': verifier}),
        )
        .timeout(const Duration(seconds: 20));
  } finally {
    if (client == null) own.close();
  }
  Object? body;
  try {
    body = jsonDecode(response.body);
  } on FormatException {
    body = null;
  }
  final tokenHash = body is Map ? body['token_hash'] : null;
  if (response.statusCode != 200 || tokenHash is! String || tokenHash.isEmpty) {
    final error = body is Map && body['error'] is String ? body['error'] as String : 'zalo_failed';
    throw AuthException(error);
  }
  await (auth ?? Supabase.instance.client.auth)
      .verifyOTP(type: OtpType.magiclink, tokenHash: tokenHash);
}

String zaloAuthErrorMessage(Object error) {
  final text = error is AuthException ? error.message : error.toString();
  return switch (text) {
    'access_denied' => 'Bạn đã hủy đăng nhập Zalo. Có thể thử lại hoặc dùng cách khác.',
    'provider_disabled' || 'zalo_not_configured' =>
      'Đăng nhập Zalo chưa được bật. Bạn vẫn có thể dùng Google hoặc email.',
    'too_many_attempts' => 'Bạn đã thử quá nhiều lần. Vui lòng đợi khoảng 10 phút rồi thử lại.',
    'user_banned' => 'Tài khoản này đang bị khóa. Vui lòng liên hệ Passy để được hỗ trợ.',
    'zalo_state_mismatch' || 'zalo_expired' || 'zalo_code_rejected' =>
      'Phiên đăng nhập Zalo đã hết hạn. Vui lòng bấm đăng nhập Zalo lại.',
    _ => 'Chưa đăng nhập được bằng Zalo. Vui lòng thử lại hoặc dùng cách khác.',
  };
}

/// Báo kết quả đăng nhập Zalo trên Android cho trang đăng nhập và màn hình chính.
/// null nghĩa là đã đăng nhập xong.
final zaloSignInResults = StreamController<String?>.broadcast();

StreamSubscription<Uri>? _appLinkSubscription;

/// Android: nhận lại kết quả khi Zalo mở lại app qua vn.passy.app://login-callback.
void listenForZaloAppLinks() {
  if (kIsWeb || _appLinkSubscription != null) return;
  try {
    _appLinkSubscription = AppLinks().uriLinkStream.listen((uri) async {
      final result = ZaloReturn.fromAppLink(uri);
      if (result == null) return;
      try {
        await completePassyZaloSignIn(result);
        zaloSignInResults.add(null);
      } catch (error) {
        zaloSignInResults.add(zaloAuthErrorMessage(error));
      }
    }, onError: (Object _) {});
  } catch (_) {
    // Thiết bị không hỗ trợ liên kết vào app: nút Zalo vẫn mở được trang, chỉ không tự quay về.
  }
}
