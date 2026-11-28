import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

const _googleMapsKey = String.fromEnvironment('PASSY_GOOGLE_MAPS_KEY');
const googleEmbedEnabled = _googleMapsKey != '';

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
