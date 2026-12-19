import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;
import 'error_report.dart';

@JS('passyVideoPoster')
external JSPromise<JSString> _poster(JSUint8Array bytes, JSString mime);

Future<Uint8List?> listingVideoPoster(Uint8List bytes, String mime) async {
  try {
    return base64Decode((await _poster(bytes.toJS, mime.toJS).toDart).toDart);
  } catch (failure, trace) { reportPassyError(failure, trace, 'listing_video_web:14');
    return null;
  }
}

@JS('passyMountListingVideo')
external JSFunction _mountVideo(
  web.HTMLElement host,
  JSString url,
  JSString poster,
  JSFunction swipe,
);

class ListingVideo extends StatefulWidget {
  const ListingVideo({
    super.key,
    required this.url,
    required this.poster,
    required this.onSwipe,
  });
  final String url, poster;
  final ValueChanged<int> onSwipe;

  @override
  State<ListingVideo> createState() => _ListingVideoState();
}

class _ListingVideoState extends State<ListingVideo> {
  JSFunction? stop;

  @override
  void dispose() {
    stop?.callAsFunction(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'div',
    onElementCreated: (element) {
      stop?.callAsFunction(null);
      stop = _mountVideo(
        element as web.HTMLElement,
        widget.url.toJS,
        widget.poster.toJS,
        ((JSNumber delta) {
          if (mounted) widget.onSwipe(delta.toDartInt);
        }).toJS,
      );
    },
  );
}
