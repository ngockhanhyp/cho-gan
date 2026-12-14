// Public project configuration, not a server credential.
const passySupabaseUrl = String.fromEnvironment(
  'PASSY_SUPABASE_URL',
  defaultValue: 'https://yfqvfkmbvaaujheiivuz.supabase.co',
);
const passySupabasePublishableKey = String.fromEnvironment(
  'PASSY_SUPABASE_PUBLISHABLE_KEY',
  defaultValue: 'sb_publishable_VtzXKFOkFZzwNQxWLjG57w_YMBwDNpC',
);
