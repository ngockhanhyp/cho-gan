import 'market_map_viewport.dart';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;
import 'error_report.dart';

const _googleMapsKey = String.fromEnvironment('PASSY_GOOGLE_MAPS_KEY');
const _goongTilesKey = String.fromEnvironment('PASSY_GOONG_TILES_KEY');
const goongMapEnabled = _goongTilesKey != '';
const googleEmbedEnabled = _googleMapsKey != '';
const interactiveMapEnabled = goongMapEnabled || googleEmbedEnabled;

Widget googleMarketEmbed(String query) {
  final url = Uri.https('www.google.com', '/maps/embed/v1/place', {
    'key': _googleMapsKey,
    'q': query,
  });
  return HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      frame
        ..src = url.toString()
        ..title = 'Google Maps · $query'
        ..referrerPolicy = 'strict-origin-when-cross-origin';
      frame.style
        ..width = '100%'
        ..height = '100%'
        ..border = '0';
    },
  );
}

class InteractiveGooglePicker extends StatefulWidget {
  final double lat, lng;
  final bool hasPoint;
  final void Function(double, double) onPoint;
  final Widget fallback;
  const InteractiveGooglePicker({
    required this.fallback,
    super.key,
    required this.lat,
    required this.lng,
    required this.hasPoint,
    required this.onPoint,
  });
  @override
  State<InteractiveGooglePicker> createState() => _GooglePickerState();
}

@JS('passyPointMap')
external JSPromise<JSFunction> _pointMap(
  web.HTMLElement node,
  JSString key,
  JSNumber lat,
  JSNumber lng,
  JSBoolean hasPoint,
  JSFunction onPoint,
);

@JS('passyGoongPointMap')
external JSPromise<JSFunction> _goongPointMap(
  web.HTMLElement node,
  JSString key,
  JSNumber lat,
  JSNumber lng,
  JSBoolean hasPoint,
  JSFunction onPoint,
);

class _GooglePickerState extends State<InteractiveGooglePicker> {
  JSFunction? update;
  bool failed = false;
  Future<void> mount(Object node) async {
    try {
      final callback = ((JSNumber lat, JSNumber lng) {
        if (mounted) widget.onPoint(lat.toDartDouble, lng.toDartDouble);
      }).toJS;
      final element = node as web.HTMLElement;
      final lat = widget.lat.toJS, lng = widget.lng.toJS;
      final hasPoint = widget.hasPoint.toJS;
      final handler =
          await (goongMapEnabled
                  ? _goongPointMap(
                      element,
                      _goongTilesKey.toJS,
                      lat,
                      lng,
                      hasPoint,
                      callback,
                    )
                  : _pointMap(
                      element,
                      _googleMapsKey.toJS,
                      lat,
                      lng,
                      hasPoint,
                      callback,
                    ))
              .toDart;
      if (!mounted) {
        handler.callAsFunction(null);
        return;
      }
      update = handler;
      if (widget.hasPoint)
        update?.callAsFunction(null, widget.lat.toJS, widget.lng.toJS);
    } catch (failure, trace) { reportPassyError(failure, trace, 'google_map_web:108');
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void didUpdateWidget(covariant InteractiveGooglePicker old) {
    super.didUpdateWidget(old);
    if (widget.hasPoint &&
        (old.lat != widget.lat || old.lng != widget.lng || !old.hasPoint)) {
      update?.callAsFunction(null, widget.lat.toJS, widget.lng.toJS);
    }
  }

  @override
  void dispose() {
    update?.callAsFunction(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !interactiveMapEnabled || failed
      ? widget.fallback
      : HtmlElementView.fromTagName(tagName: 'div', onElementCreated: mount);
}

@JS('passyMarketArea')
external JSPromise<JSString> _reverse(JSString key, JSNumber lat, JSNumber lng);
Future<String?> googleAreaComponents(double lat, double lng) async {
  if (!googleEmbedEnabled) return null;
  try {
    return (await _reverse(
      _googleMapsKey.toJS,
      lat.toJS,
      lng.toJS,
    ).toDart.timeout(const Duration(seconds: 6))).toDart;
  } catch (failure, trace) { reportPassyError(failure, trace, 'google_map_web:144');
    return null;
  }
}

@JS('passyListingsMap')
external JSPromise<JSFunction> _groups(
  web.HTMLElement node,
  JSString key,
  JSNumber lat,
  JSNumber lng,
  JSNumber zoom,
  JSString points,
  JSFunction onGroup,
  JSFunction onMove,
  JSBoolean preview,
  JSBoolean fitPins,
);

@JS('passyGoongListingsMap')
external JSPromise<JSFunction> _goongGroups(
  web.HTMLElement node,
  JSString key,
  JSNumber lat,
  JSNumber lng,
  JSNumber zoom,
  JSString points,
  JSFunction onGroup,
  JSFunction onMove,
  JSBoolean preview,
  JSBoolean fitPins,
);

class GoogleListingsMap extends StatefulWidget {
  final double lat, lng, zoom;
  final String points;
  final void Function(List<int>) onGroup;
  final void Function(double, double) onMove;
  final bool preview, fitPins;
  final ValueChanged<MarketMapViewport>? onViewport;
  final Widget fallback;
  const GoogleListingsMap({
    required this.fallback,
    super.key,
    required this.lat,
    required this.lng,
    required this.zoom,
    required this.points,
    required this.onGroup,
    required this.onMove,
    this.onViewport,
    this.preview = false,
    this.fitPins = false,
  });
  @override
  State<GoogleListingsMap> createState() => _GoogleGroups();
}

class _GoogleGroups extends State<GoogleListingsMap> {
  JSFunction? cleanup;
  bool failed = false;
  Future<void> mount(Object node) async {
    try {
      final cb = ((JSNumber index, JSString? members) {
        if (mounted) widget.onGroup(members == null ? [index.toDartInt] :
            members.toDart.split(',').map(int.parse).toList());
      }).toJS;
      final move = ((JSNumber lat, JSNumber lng, JSNumber south, JSNumber west,
          JSNumber north, JSNumber east, JSNumber zoom) {
        if (!mounted) return;
        widget.onMove(lat.toDartDouble, lng.toDartDouble);
        widget.onViewport?.call((
          lat: lat.toDartDouble, lng: lng.toDartDouble,
          south: south.toDartDouble, west: west.toDartDouble,
          north: north.toDartDouble, east: east.toDartDouble, zoom: zoom.toDartDouble,
        ));
      }).toJS;
      final element = node as web.HTMLElement;
      final lat = widget.lat.toJS, lng = widget.lng.toJS;
      final zoom = widget.zoom.toJS, points = widget.points.toJS;
      final result =
          await (goongMapEnabled
                  ? _goongGroups(
                      element,
                      _goongTilesKey.toJS,
                      lat,
                      lng,
                      zoom,
                      points,
                      cb,
                      move,
                      widget.preview.toJS,
                      widget.fitPins.toJS,
                    )
                  : _groups(
                      element,
                      _googleMapsKey.toJS,
                      lat,
                      lng,
                      zoom,
                      points,
                      cb,
                      move,
                      widget.preview.toJS,
                      widget.fitPins.toJS,
                    ))
              .toDart;
      if (mounted) {
        cleanup = result;
      } else {
        result.callAsFunction(null);
      }
    } catch (failure, trace) { reportPassyError(failure, trace, 'google_map_web:256');
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    cleanup?.callAsFunction(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !interactiveMapEnabled || failed
      ? widget.fallback
      : HtmlElementView.fromTagName(tagName: 'div', onElementCreated: mount);
}
