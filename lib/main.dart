import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_app.dart';
import 'error_report.dart';
import 'i18n.dart';
import 'locale_url_stub.dart' if (dart.library.js_interop) 'locale_url_web.dart';
import 'passy_sentry.dart';
import 'listing_url_strategy_stub.dart'
    if (dart.library.js_interop) 'listing_url_strategy_web.dart';
import 'social_auth.dart';
import 'supabase_config.dart';

Future<void> main() async {
  configureListingUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  await runPassyWithSentry(_start);
}

Future<void> _start() async {
  installPassyErrorHandlers();
  await PassyLocale.initialize();
  final entry = Uri.base;
  final callbackMessage = socialCallbackMessage(entry);
  await Supabase.initialize(
    url: passySupabaseUrl,
    publishableKey: passySupabasePublishableKey,
  );
  if (Supabase.instance.client.auth.currentSession != null) protectPassyOAuthBack(entry);
  sendPassySentryTestError(entry);
  runApp(ChoGan(authMessage: callbackMessage));
}
