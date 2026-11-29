// Public project configuration, not a server credential.
const _productionUrl = 'https://yfqvfkmbvaaujheiivuz.supabase.co';
const _productionKey =
    'sb_publishable_VtzXKFOkFZzwNQxWLjG57w_YMBwDNpC';

const passyIsTest = bool.fromEnvironment('PASSY_TEST');
const passySupabaseUrl = passyIsTest
    ? String.fromEnvironment('PASSY_TEST_SUPABASE_URL')
    : _productionUrl;
const passySupabasePublishableKey = passyIsTest
    ? String.fromEnvironment('PASSY_TEST_SUPABASE_KEY')
    : _productionKey;

bool passyBackendIsConfigured(Uri location) {
  final testPath = location.pathSegments.firstOrNull == 'test';
  if (testPath != passyIsTest) return false;
  if (!passyIsTest) return true;
  final endpoint = Uri.tryParse(passySupabaseUrl);
  return endpoint != null &&
      endpoint.scheme == 'https' &&
      endpoint.host.endsWith('.supabase.co') &&
      endpoint.host != Uri.parse(_productionUrl).host &&
      passySupabasePublishableKey.startsWith('sb_publishable_') &&
      passySupabasePublishableKey != _productionKey;
}
