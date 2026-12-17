import 'listing_url.dart';

// Public project configuration, not a server credential.
const productionUrl = String.fromEnvironment(
  'PASSY_SUPABASE_URL',
  defaultValue: 'https://yfqvfkmbvaaujheiivuz.supabase.co',
);
const productionKey = String.fromEnvironment(
  'PASSY_SUPABASE_PUBLISHABLE_KEY',
  defaultValue: 'sb_publishable_VtzXKFOkFZzwNQxWLjG57w_YMBwDNpC',
);

const stagingUrl = 'https://efhxwiqbbmtctwjzunpw.supabase.co';
const stagingKey = 'sb_publishable_9AYqcaZB_3eJmg-DU8Lm_g_Uy8WD2mj';

// Pages builds both sites from the main workflow. Select once at startup,
// including direct links to listings and OAuth callbacks under /test/.
({String url, String key}) supabaseForWeb(Uri uri) =>
    passyBasePath(uri) == '/test/'
    ? (url: stagingUrl, key: stagingKey)
    : (url: productionUrl, key: productionKey);

final _project = const bool.fromEnvironment('dart.library.js_interop')
    ? supabaseForWeb(Uri.base)
    : (url: productionUrl, key: productionKey);
final passySupabaseUrl = _project.url;
final passySupabasePublishableKey = _project.key;
