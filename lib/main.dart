import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_app.dart';
import 'i18n.dart';
import 'locale_url_stub.dart' if (dart.library.js_interop) 'locale_url_web.dart';
import 'listing_url_strategy_stub.dart'
    if (dart.library.js_interop) 'listing_url_strategy_web.dart';
import 'social_auth.dart';
import 'supabase_config.dart';

Future<void> main() async {
  configureListingUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  await PassyLocale.initialize();
  final entry = Uri.base;
  final emailLink = await readPassyEmailLink(entry);
  final callbackMessage = socialCallbackMessage(entry) ?? emailLink.message;
  await Supabase.initialize(
    url: passySupabaseUrl,
    publishableKey: passySupabasePublishableKey,
  );
  if (Supabase.instance.client.auth.currentSession != null) protectPassyOAuthBack(entry);
  runApp(
    ChoGan(
      authMessage: callbackMessage,
      startInRecovery: emailLink.isRecovery &&
          Supabase.instance.client.auth.currentSession != null,
    ),
  );
}
