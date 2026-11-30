part of 'cloud_app.dart';

typedef PassyMediaFile = ({Uint8List bytes, String mime});

Future<PassyMediaFile?> capturePassyMedia() async {
  final bytes = await capturePassyPhoto();
  if (bytes == null) return null;
  final mime = _listingImageMime(bytes);
  if (mime == null || bytes.length > 5 * 1024 * 1024) {
    throw const FormatException('Chọn ảnh JPG, PNG hoặc WebP tối đa 5 MB.');
  }
  return (bytes: bytes, mime: mime);
}

String? _passyVideoMime(Uint8List bytes) => switch (bytes) {
  [_, _, _, _, 0x66, 0x74, 0x79, 0x70, ...] => 'video/mp4',
  [0x1a, 0x45, 0xdf, 0xa3, ...] => 'video/webm',
  _ => null,
};

Future<String> uploadPassyMedia(String bucket, PassyMediaFile media) async {
  final uid = db.auth.currentUser!.id;
  final name =
      '$uid/${DateTime.now().microsecondsSinceEpoch}.${media.mime.split('/').last}';
  await db.storage
      .from(bucket)
      .uploadBinary(
        name,
        media.bytes,
        fileOptions: FileOptions(contentType: media.mime),
      );
  return name;
}

Future<void> openPassyMedia(
  BuildContext context,
  String bucket,
  String path, {
  bool private = false,
}) async {
  try {
    final storage = db.storage.from(bucket);
    final url = private
        ? await storage.createSignedUrl(path, 120)
        : storage.getPublicUrl(path);
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && context.mounted) notice(context, 'Chưa mở được tệp.');
  } catch (_) {
    if (context.mounted) notice(context, 'Chưa mở được tệp.');
  }
}

Future<({List<PassyMediaFile> files, bool skipped})> pickMixedPassyMedia({
  required int limit,
  bool imagesOnly = false,
}) async {
  final picker = ImagePicker();
  final chosen = imagesOnly
      ? await picker.pickMultiImage(
          limit: limit,
          maxWidth: 1600,
          imageQuality: 82,
        )
      : await picker.pickMultipleMedia(
          limit: limit,
          maxWidth: 1600,
          imageQuality: 82,
        );
  final accepted = <PassyMediaFile>[];
  var skipped = false;
  for (final file in chosen.take(limit)) {
    if (await file.length() > 20 * 1024 * 1024) {
      skipped = true;
      continue;
    }
    final bytes = await file.readAsBytes();
    final image = _listingImageMime(bytes);
    final mime = image ?? (imagesOnly ? null : _passyVideoMime(bytes));
    if (mime == null || (image != null && bytes.length > 5 * 1024 * 1024)) {
      skipped = true;
      continue;
    }
    accepted.add((bytes: bytes, mime: mime));
  }
  return (files: accepted, skipped: skipped);
}
