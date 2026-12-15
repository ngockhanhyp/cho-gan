import 'dart:js_interop';
import 'dart:typed_data';

/// What `web/passy-photo.js` hands back: the final upload bytes and their type.
extension type _EncodedPhoto._(JSObject _) implements JSObject {
  external String get type;
  external JSUint8Array get bytes;
}

@JS('passyEncodePhoto')
external JSPromise<_EncodedPhoto> _encodePhoto(
  JSUint8Array bytes, JSNumber edge, JSBoolean square, JSBoolean jpeg,
);

/// Why a photo could not be prepared, so the app can say something useful.
enum PassyPhotoProblem { heic, unreadable }

class PassyPhotoException implements Exception {
  const PassyPhotoException(this.problem);
  final PassyPhotoProblem problem;
}

/// Decodes any photo the browser can open and encodes it once for upload:
/// long edge at most [edge] px (or a centred [edge] px square), WebP where the
/// browser can write it and JPEG otherwise (always JPEG when [jpeg]), without
/// EXIF data.
Future<({Uint8List bytes, String mime})> encodePassyPhoto(
  Uint8List bytes, {
  required int edge,
  bool square = false,
  bool jpeg = false,
}) async {
  try {
    final result = await _encodePhoto(bytes.toJS, edge.toJS, square.toJS, jpeg.toJS).toDart;
    final mime = result.type;
    final data = result.bytes.toDart;
    if ((mime != 'image/webp' && mime != 'image/jpeg') || data.isEmpty) {
      throw const PassyPhotoException(PassyPhotoProblem.unreadable);
    }
    return (bytes: data, mime: mime);
  } on PassyPhotoException {
    rethrow;
  } catch (error) {
    throw PassyPhotoException(error.toString().contains('heic')
        ? PassyPhotoProblem.heic
        : PassyPhotoProblem.unreadable);
  }
}

/// True on the web, where every photo is re-encoded by [encodePassyPhoto].
const passyPhotosEncodedLocally = true;
