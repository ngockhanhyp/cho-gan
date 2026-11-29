import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('passyCapturePhoto')
external JSPromise<JSString?> _capture();

Future<Uint8List?> capturePassyPhoto() async {
  final photo = await _capture().toDart;
  return photo == null ? null : base64Decode(photo.toDart);
}
