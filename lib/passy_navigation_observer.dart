import 'package:flutter/widgets.dart';

/// Hands screen changes to the error tracker once it has started. Sentry is
/// loaded after the first screen is drawn, so the app keeps this stand-in.
class PassyNavigatorObserver extends NavigatorObserver {
  static NavigatorObserver? delegate;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      delegate?.didPush(route, previousRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      delegate?.didPop(route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      delegate?.didRemove(route, previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      delegate?.didReplace(newRoute: newRoute, oldRoute: oldRoute);
}
