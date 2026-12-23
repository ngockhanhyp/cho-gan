import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'market_map_viewport.dart';
import 'error_report.dart';

const _googleMapsKey = String.fromEnvironment('PASSY_GOOGLE_MAPS_KEY');
const _goongTilesKey = String.fromEnvironment('PASSY_GOONG_TILES_KEY');
const goongMapEnabled = _goongTilesKey != '';
bool get interactiveMapEnabled =>
    defaultTargetPlatform == TargetPlatform.android &&
    (goongMapEnabled || _googleMapsKey.isNotEmpty);

// Directions open in the device's maps application.
const googleEmbedEnabled = false;
Widget googleMarketEmbed(String query) => const SizedBox.shrink();
Future<String?> googleAreaComponents(double lat, double lng) async => null;

class InteractiveGooglePicker extends StatelessWidget {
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
  Widget build(BuildContext context) => _AndroidMap(picker: this);
}

class GoogleListingsMap extends StatelessWidget {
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
  Widget build(BuildContext context) => _AndroidMap(listings: this);
}

// Only map events cross this bridge. Account and listing records stay in Flutter.
class _AndroidMap extends StatefulWidget {
  const _AndroidMap({this.picker, this.listings});
  final InteractiveGooglePicker? picker;
  final GoogleListingsMap? listings;
  @override
  State<_AndroidMap> createState() => _AndroidMapState();
}

class _AndroidMapState extends State<_AndroidMap> {
  WebViewController? controller;
  Timer? timeout;
  bool failed = false, ready = false;
  @override
  void initState() {
    super.initState();
    if (interactiveMapEnabled) unawaited(start());
  }

  // Keep keys, URLs and coordinates out of CI and device logs.
  void fail([String reason = 'bridge']) {
    if (!mounted || failed) return;
    debugPrint('PassyMapResult: $reason');
    timeout?.cancel();
    if (mounted && !failed) setState(() => failed = true);
  }

  Future<void> start() async {
    timeout = Timer(const Duration(seconds: 25), () => fail("timeout"));
    try {
      // Serve the same scripts from the Passy site as the browser. No keys
      // or user coordinates are passed through URLs, HTTP logs or redirects.
      final page = Uri.https(
        const bool.fromEnvironment('PASSY_STAGING')
            ? 'passy-staging.pages.dev'
            : 'passy.id.vn',
        '/android-map.html',
      );
      final loaded = Completer<bool>();
      void finish(bool ok) {
        if (!loaded.isCompleted) loaded.complete(ok);
      }

      final view = WebViewController();
      await view.setJavaScriptMode(JavaScriptMode.unrestricted);
      await view.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) => request.url == page.toString()
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (url) => finish(url == page.toString()),
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) finish(false);
          },
        ),
      );
      await view.addJavaScriptChannel('PassyMap', onMessageReceived: receive);
      if (!mounted || failed) return;
      setState(() => controller = view);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || failed) return;
      await view.loadRequest(page);
      final ok = await loaded.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => false,
      );
      if (!mounted || failed) return;
      if (!ok || await view.currentUrl() != page.toString()) {
        fail('page');
        return;
      }
      if (!mounted || failed) return;
      final p = widget.picker;
      final l = widget.listings;
      final args = jsonEncode([
        goongMapEnabled ? _goongTilesKey : _googleMapsKey,
        p?.lat ?? l!.lat,
        p?.lng ?? l!.lng,
        if (p != null) p.hasPoint else ...[l!.zoom, l.points],
      ]).replaceAll('<', r'\u003c');
      final name = goongMapEnabled ? 'passyGoong' : 'passy';
      final invoke = p != null
          ? '${name}PointMap(node,...args,send("point"))'
          : '${name}ListingsMap(node,...args,send("group"),send("move"),${l!.preview},${l.fitPins})';
      await view.runJavaScript('''
(() => {
if(location.href!==${jsonEncode(page.toString())} || !document.querySelector('[data-passy-map="1"]')) {
  PassyMap.postMessage('["error","page"]');
  return;
}
const node=document.getElementById("map"),args=$args;
const send=type=>(...a)=>PassyMap.postMessage(JSON.stringify([type,...a]));
const report=send("error");
window.gm_authFailure=()=>report("auth");
function start(){
  if(!node.clientWidth || !node.clientHeight) return requestAnimationFrame(start);
  $invoke.then(fn=>{window.updatePoint=fn;send("ready")()}).catch(error=>{
    const reason=String(error?.message||error);
    report(/401|403|unauthorized|forbidden/i.test(reason)?"auth":
      /webgl|context/i.test(reason)?"graphics":
      /SDK/i.test(reason)?"sdk":/timed out/i.test(reason)?"tiles":
      /fetch|network|load|http/i.test(reason)?"network":"init");
  });
}
requestAnimationFrame(start);
})();
''');
    } catch (failure, trace) { reportPassyError(failure, trace, 'google_map_stub:172');
      fail();
    }
  }

  void receive(JavaScriptMessage message) {
    if (!mounted || failed || message.message.length > 2048) return;
    try {
      final data = jsonDecode(message.message) as List;
      if (data.isEmpty) return;
      if (data.first == 'error') {
        const reasons = {
          'page',
          'auth',
          'graphics',
          'sdk',
          'tiles',
          'network',
          'init',
        };
        final code = data.elementAtOrNull(1);
        fail(code is String && reasons.contains(code) ? code : 'bridge');
        return;
      }
      if (data.first == 'ready') {
        timeout?.cancel();
        debugPrint(
          goongMapEnabled ? 'PassyMapResult: goong' : 'PassyMapResult: google',
        );
        setState(() => ready = true);
        syncPoint();
        return;
      }
      final l = widget.listings;
      if (l?.preview == true) return;
      if (data.first == 'group' && l != null) {
        final i = data[1] as int;
        final ids = data.length > 2 && data[2] is String
            ? (data[2] as String).split(',').map(int.parse).toList() : [i];
        final length = (jsonDecode(l.points) as List).length;
        if (ids.isNotEmpty && ids.every((id) => id >= 0 && id < length)) l.onGroup(ids);
        return;
      }
      final v = data.skip(1).cast<num>().map((n) => n.toDouble()).toList();
      if (v.length < 2 ||
          v.any((n) => !n.isFinite) ||
          v[0].abs() > 90 ||
          v[1].abs() > 180) {
        return;
      }
      if (data.first == 'point') widget.picker?.onPoint(v[0], v[1]);
      if (data.first == 'move' && l != null && v.length == 7) {
        l.onMove(v[0], v[1]);
        l.onViewport?.call((
          lat: v[0],
          lng: v[1],
          south: v[2],
          west: v[3],
          north: v[4],
          east: v[5],
          zoom: v[6],
        ));
      }
    } on FormatException {
      return;
    } on TypeError {
      return;
    } on RangeError {
      return;
    }
  }

  void syncPoint() {
    final p = widget.picker;
    if (ready && !failed && p != null && p.hasPoint) {
      controller
          ?.runJavaScript('window.updatePoint(${p.lat},${p.lng})')
          .catchError((_) => fail());
    }
  }

  @override
  void didUpdateWidget(_AndroidMap old) {
    super.didUpdateWidget(old);
    if (old.picker?.lat != widget.picker?.lat ||
        old.picker?.lng != widget.picker?.lng ||
        old.picker?.hasPoint != widget.picker?.hasPoint) {
      syncPoint();
    }
  }

  @override
  void dispose() {
    timeout?.cancel();
    // Release WebGL resources immediately when switching from preview to map.
    controller?.runJavaScript('window.updatePoint?.()').catchError((_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!interactiveMapEnabled || failed) {
      return widget.picker?.fallback ?? widget.listings!.fallback;
    }
    const loader = Center(child: CircularProgressIndicator(strokeWidth: 2));
    if (controller == null) return loader;
    final preview = widget.listings?.preview ?? false;
    return IgnorePointer(
      ignoring: preview,
      child: Stack(
        fit: StackFit.expand,
        children: [
          WebViewWidget(
            controller: controller!,
            gestureRecognizers: {
              if (!preview)
                Factory<OneSequenceGestureRecognizer>(
                  EagerGestureRecognizer.new,
                ),
            },
          ),
          if (!ready) const IgnorePointer(child: loader),
        ],
      ),
    );
  }
}
