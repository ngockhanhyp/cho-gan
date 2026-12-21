import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_app.dart';
import 'error_report.dart';
import 'i18n.dart';
import 'locale_url_stub.dart' if (dart.library.js_interop) 'locale_url_web.dart';
import 'passy_sentry.dart' deferred as tracking;
import 'listing_url_strategy_stub.dart'
    if (dart.library.js_interop) 'listing_url_strategy_web.dart';
import 'social_auth.dart';
import 'supabase_config.dart';
import 'zalo_auth.dart';
import 'zalo_return_stub.dart' if (dart.library.js_interop) 'zalo_return_web.dart';

Future<void> main() async {
  configureListingUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  installPassyErrorHandlers();
  final entry = Uri.base;
  final callbackMessage = socialCallbackMessage(entry);
  // The language and the saved sign-in are both read from this device, so
  // they load side by side and the first screen already knows who is signed
  // in (no guest screen flashes before an account appears).
  await Future.wait([
    PassyLocale.initialize(),
    Supabase.initialize(
      url: passySupabaseUrl,
      publishableKey: passySupabasePublishableKey,
    ),
  ]);
  // Only right after zalo-callback.html: finish the Zalo sign-in first.
  final zaloMessage = await _finishZaloWebReturn();
  if (Supabase.instance.client.auth.currentSession != null) protectPassyOAuthBack(entry);
  listenForZaloAppLinks();
  runApp(ChoGan(authMessage: callbackMessage ?? zaloMessage));
  // Error tracking downloads its own script, so it starts once the first
  // screen is on show instead of holding the loading screen.
  // Its code is a separate download, fetched only after that too.
  unawaited(WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) async {
    try {
      await tracking.loadLibrary();
      await tracking.startPassySentry(entry);
    } catch (error, stack) {
      reportPassyError(error, stack, 'sentry:load');
    }
  }));
}

/// Web: trang zalo-callback.html vừa mở lại app với kết quả Zalo.
Future<String?> _finishZaloWebReturn() async {
  final parameters = takeZaloWebReturn();
  final result = parameters == null ? null : ZaloReturn.fromParameters(parameters);
  if (result == null) return null;
  try {
    await completePassyZaloSignIn(result).timeout(const Duration(seconds: 25));
    return 'Đã đăng nhập bằng Zalo.';
  } catch (error) {
    return zaloAuthErrorMessage(error);
  }
}
