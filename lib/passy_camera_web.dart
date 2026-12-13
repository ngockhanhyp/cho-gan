import 'dart:js_interop';
import 'dart:typed_data';

/// What `passyCapturePhoto` in web/passy-camera.js hands back: the frame
/// already sized and encoded by web/passy-photo.js.
extension type _CapturedPhoto._(JSObject _) implements JSObject {
  external JSUint8Array get bytes;
}

@JS('passyCapturePhoto')
external JSPromise<_CapturedPhoto?> _capture();

Future<Uint8List?> capturePassyPhoto() async {
  final photo = await _capture().toDart;
  return photo?.bytes.toDart;
}
