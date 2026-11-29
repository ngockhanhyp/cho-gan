part of 'cloud_app.dart';

typedef PassyMediaFile = ({Uint8List bytes, String mime});

Future<PassyMediaFile?> pickPassyMedia({
  bool camera = false,
  bool video = false,
}) async {
  Uint8List? bytes;
  if (camera) {
    bytes = await capturePassyPhoto();
  } else {
    final picker = ImagePicker();
    final file = video
        ? await picker.pickVideo(source: ImageSource.gallery)
        : await picker.pickImage(
            source: ImageSource.gallery,
            maxWidth: 1600,
            imageQuality: 82,
          );
    if (file != null) {
      if (await file.length() > (video ? 20 : 5) * 1024 * 1024) {
        throw const FormatException('Tệp vượt quá dung lượng cho phép.');
      }
      bytes = await file.readAsBytes();
    }
  }
  if (bytes == null) return null;
  final mime = video ? _passyVideoMime(bytes) : _listingImageMime(bytes);
  if (mime == null || bytes.length > (video ? 20 : 5) * 1024 * 1024) {
    throw FormatException(
      video
          ? 'Chọn video MP4 hoặc WebM tối đa 20 MB.'
          : 'Chọn ảnh JPG, PNG hoặc WebP tối đa 5 MB.',
    );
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
