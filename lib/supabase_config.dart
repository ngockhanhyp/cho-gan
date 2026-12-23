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

const stagingBuild = bool.fromEnvironment('PASSY_STAGING');
const stagingProject = (url: stagingUrl, key: stagingKey);
const productionProject = (url: productionUrl, key: productionKey);

// Resolve once before initializing Auth. A staging build must stay isolated
// even when opened outside /test/ (local previews and Android).
({String url, String key}) projectForBuild({
  required bool staging,
  Uri? webUri,
}) {
  if (staging) return stagingProject;
  if (webUri != null &&
      (passyBasePath(webUri) == '/test/' ||
          webUri.host == 'test.passy.id.vn' ||
          webUri.host == 'passy-staging.pages.dev' ||
          webUri.host.endsWith('.passy-staging.pages.dev'))) {
    return stagingProject;
  }
  return productionProject;
}

({String url, String key}) supabaseForWeb(Uri uri) =>
    projectForBuild(staging: stagingBuild, webUri: uri);

final _project = const bool.fromEnvironment('dart.library.js_interop')
    ? supabaseForWeb(Uri.base)
    : projectForBuild(staging: stagingBuild);
final passySupabaseUrl = _project.url;
final passySupabasePublishableKey = _project.key;
