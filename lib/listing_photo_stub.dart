import 'dart:typed_data';

enum PassyPhotoProblem { heic, unreadable }

class PassyPhotoException implements Exception {
  const PassyPhotoException(this.problem);
  final PassyPhotoProblem problem;
}

/// Outside the browser the system photo picker already resizes and compresses
/// (see the maxWidth/imageQuality passed to image_picker), so there is no second
/// encoder here.
Future<({Uint8List bytes, String mime})> encodePassyPhoto(
  Uint8List bytes, {
  required int edge,
  bool square = false,
  bool jpeg = false,
}) async =>
    throw const PassyPhotoException(PassyPhotoProblem.unreadable);

const passyPhotosEncodedLocally = false;
