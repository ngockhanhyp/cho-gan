import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('passyEncodeListingJpeg')
external JSPromise<JSString> _encode(
  JSUint8Array bytes, JSString mime, JSNumber size, JSBoolean square,
);

Future<Uint8List?> encodeListingJpeg(
  Uint8List bytes,
  String mime,
  int size,
  bool square,
) async {
  try {
    return base64Decode((await _encode(bytes.toJS, mime.toJS, size.toJS, square.toJS).toDart).toDart);
  } catch (_) {
    return null;
  }
}
