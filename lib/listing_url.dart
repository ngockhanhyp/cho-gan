final listingUuid = RegExp(
  r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
  caseSensitive: false,
);
final _legacyListingSuffix = RegExp(r'-([0-9a-f]{8})$', caseSensitive: false);

String listingRoute(String id) => '/do/${id.toLowerCase()}/';

String? listingAddressKey(String path) {
  final segments = Uri.tryParse(path.replaceFirst(RegExp(r'/$'), ''))
      ?.pathSegments;
  if (segments == null || segments.length != 2 || segments.first != 'do') {
    return null;
  }
  final key = segments.last.toLowerCase();
  return listingUuid.hasMatch(key)
      ? key
      : _legacyListingSuffix.firstMatch(key)?.group(1);
}

String passyBasePath(Uri uri) =>
    uri.path == '/test' || uri.path.startsWith('/test/') ? '/test/' : '/';

Uri publicListingUrl(Uri current, String id) => current.resolve(
  '${passyBasePath(current)}${listingRoute(id).substring(1)}',
);

bool isListingAddress(String path) =>
    path.startsWith('/do/') || path.startsWith('/listing/');

String? listingRouteKey(String path) => path.startsWith('/listing/')
    ? path.substring('/listing/'.length)
    : listingAddressKey(path);

String browserListingRoute(Uri uri) {
  if (isListingAddress(uri.fragment)) return uri.fragment;
  final base = passyBasePath(uri);
  if (!uri.path.startsWith(base)) return '/';
  final route = '/${uri.path.substring(base.length)}';
  return route.startsWith('/do/') ? route : '/';
}
