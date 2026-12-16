import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

enum PassyPhotoProblem { heic, unreadable }

class PassyPhotoException implements Exception {
  const PassyPhotoException(this.problem);
  final PassyPhotoProblem problem;
}

/// Android (and other non-web builds): the same result as web/passy-photo.js,
/// made with a pure-Dart encoder in a background isolate. Photos are turned
/// upright, resized so the long edge is at most [edge] (or cut to a centred
/// square), and saved as JPEG, which drops EXIF data such as GPS position.
/// Web uses WebP where the browser can write it; JPEG is used here because no
/// pure-Dart WebP encoder exists, and the files stay well under the 5 MB limit.
Future<({Uint8List bytes, String mime})> encodePassyPhoto(
  Uint8List bytes, {
  required int edge,
  bool square = false,
  bool jpeg = false,
}) async {
  if (_looksLikeHeic(bytes)) throw const PassyPhotoException(PassyPhotoProblem.heic);
  final out = await compute(_encode, (bytes: bytes, edge: edge, square: square));
  if (out == null) throw const PassyPhotoException(PassyPhotoProblem.unreadable);
  return (bytes: out, mime: 'image/jpeg');
}

const passyPhotosEncodedLocally = true;

Uint8List? _encode(({Uint8List bytes, int edge, bool square}) job) {
  final decoded = img.decodeImage(job.bytes);
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  if (job.square) {
    final side = math.min(image.width, image.height);
    image = img.copyCrop(
      image,
      x: (image.width - side) ~/ 2,
      y: (image.height - side) ~/ 2,
      width: side,
      height: side,
    );
    if (side > job.edge) {
      image = img.copyResize(image, width: job.edge, height: job.edge, interpolation: img.Interpolation.average);
    }
  } else if (math.max(image.width, image.height) > job.edge) {
    image = image.width >= image.height
        ? img.copyResize(image, width: job.edge, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: job.edge, interpolation: img.Interpolation.average);
  }
  if (image.hasAlpha) {
    // JPEG has no transparency: put transparent PNGs on white, as web does.
    final flat = img.Image(width: image.width, height: image.height)..clear(img.ColorRgb8(255, 255, 255));
    image = img.compositeImage(flat, image);
  }
  image.exif = img.ExifData();
  return img.encodeJpg(image, quality: 82);
}

bool _looksLikeHeic(Uint8List b) {
  if (b.length < 12) return false;
  final box = String.fromCharCodes(b.sublist(4, 8));
  final brand = String.fromCharCodes(b.sublist(8, 12));
  return box == 'ftyp' && const {'heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1', 'heim', 'heis'}.contains(brand);
}
