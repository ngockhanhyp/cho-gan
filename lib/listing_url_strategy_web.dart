import 'package:flutter_web_plugins/flutter_web_plugins.dart';

import 'listing_url.dart';

void configureListingUrlStrategy() => setUrlStrategy(_ListingUrlStrategy());

// Product pages have an HTTP path. Existing app routes and OAuth callbacks
// retain their hash format.
class _ListingUrlStrategy extends HashUrlStrategy {
  final String _base = passyBasePath(Uri.base);

  String _appQuery = Uri.base.query;

  @override
  String getPath() {
    final hash = super.getPath();
    return hash == '/' ? browserListingRoute(Uri.base) : hash;
  }

  @override
  String prepareExternalUrl(String internalUrl) {
    final current = Uri.base;
    if (browserListingRoute(current) == '/') _appQuery = current.query;
    if (internalUrl.startsWith('/do/')) {
      return '$_base${internalUrl.substring(1)}';
    }
    final query = _appQuery.isEmpty ? '' : '?$_appQuery';
    if (internalUrl.isEmpty || internalUrl == '/') return '$_base$query';
    return '$_base$query#$internalUrl';
  }
}
