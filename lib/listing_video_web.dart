import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

@JS('passyVideoPoster')
external JSPromise<JSString> _poster(JSUint8Array bytes, JSString mime);

Future<Uint8List?> listingVideoPoster(Uint8List bytes, String mime) async {
  try {
    return base64Decode((await _poster(bytes.toJS, mime.toJS).toDart).toDart);
  } catch (_) {
    return null;
  }
}

@JS('passyMountListingVideo')
external void _mountVideo(
  web.HTMLElement host,
  JSString url,
  JSString poster,
  JSFunction swipe,
);

class ListingVideo extends StatelessWidget {
  const ListingVideo({
    super.key,
    required this.url,
    required this.poster,
    required this.onSwipe,
  });
  final String url, poster;
  final ValueChanged<int> onSwipe;

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'div',
    onElementCreated: (element) => _mountVideo(
      element as web.HTMLElement,
      url.toJS,
      poster.toJS,
      ((JSNumber delta) {
        if (context.mounted) onSwipe(delta.toDartInt);
      }).toJS,
    ),
  );
}
