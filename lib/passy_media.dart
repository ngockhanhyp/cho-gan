part of 'cloud_app.dart';

typedef PassyMediaFile = ({Uint8List bytes, String mime});

/// Long edge of every stored photo. eBay recommends about 1600 px, Facebook
/// keeps at most 2048 px and Instagram 1080 px; 1600 px stays sharp on phones
/// and on the desktop gallery (up to about 800 px wide at 2x).
const passyPhotoEdge = 1600;

/// Square cover thumbnail used by the feed, map and every small list.
const passyThumbEdge = 480;

/// Profile photos are shown at 40 to 96 px.
const passyAvatarEdge = 512;

/// Storage refuses files over 5 MB (bucket limit). Passy's own encoder keeps
/// photos far below it; the limit stays as a guard for scripted uploads.
const passyStoredImageLimit = 5 * 1024 * 1024;

/// Upload paths are never reused (each carries a timestamp), so browsers and
/// the CDN may keep a file for a year.
const passyCacheSeconds = '31536000';

/// Largest file Passy will try to open at all. A phone photo is 2 to 15 MB and
/// a 200 MP shot about 30 MB; this only protects the tab from running out of
/// memory on something that is not a photo.
const _passyReadableLimit = 100 * 1024 * 1024;

/// Turns any photo the browser can open into the small file Passy stores.
/// On the web it is always re-encoded (WebP or JPEG, EXIF removed). Elsewhere
/// the system picker has already compressed it, so it is kept when its type is
/// one storage accepts. Returns null when the photo cannot be used.
Future<PassyMediaFile?> preparePassyPhoto(
  Uint8List bytes, {
  int edge = passyPhotoEdge,
  bool jpeg = false,
}) async {
  if (bytes.isEmpty || bytes.length > _passyReadableLimit) return null;
  if (passyPhotosEncodedLocally) {
    try {
      final encoded = await encodePassyPhoto(bytes, edge: edge, jpeg: jpeg);
      return encoded.bytes.length <= passyStoredImageLimit ? encoded : null;
    } on PassyPhotoException catch (error) {
      if (error.problem == PassyPhotoProblem.heic) rethrow;
      return null;
    }
  }
  final mime = listingImageMime(bytes);
  return mime != null && bytes.length <= passyStoredImageLimit
      ? (bytes: bytes, mime: mime)
      : null;
}

/// Square feed cover for the first photo, or null if it could not be made.
Future<PassyMediaFile?> passyFeedThumbnail(PassyMediaFile photo) async {
  if (!passyPhotosEncodedLocally) return null;
  try {
    final thumbnail = await encodePassyPhoto(photo.bytes, edge: passyThumbEdge, square: true);
    return thumbnail.bytes.length < photo.bytes.length ? thumbnail : null;
  } catch (failure, trace) { reportPassyError(failure, trace, 'passy_media:60');
    return null;
  }
}

/// A listing's cover is stored as JPEG: it is also the picture link previews
/// show (Facebook, Zalo, LinkedIn), and not all of them read WebP. The other
/// photos and every thumbnail stay WebP where the browser can write it.
Future<PassyMediaFile> passyCoverPhoto(PassyMediaFile photo) async {
  if (!passyPhotosEncodedLocally || photo.mime != 'image/webp') return photo;
  try {
    final cover = await encodePassyPhoto(photo.bytes, edge: passyPhotoEdge, jpeg: true);
    return cover.bytes.length <= passyStoredImageLimit ? cover : photo;
  } catch (failure, trace) { reportPassyError(failure, trace, 'passy_media:73');
    return photo;
  }
}

/// File extension Passy's storage paths use for a photo type.
String passyImageExtension(String mime) => switch (mime) {
  'image/png' => 'png',
  'image/webp' => 'webp',
  _ => 'jpg',
};

const passyHeicNotice =
    'Ảnh HEIC của iPhone chưa mở được trên trình duyệt này. Hãy chọn ảnh ngay trên iPhone, '
    'hoặc mở Passy bằng Safari, hoặc lưu ảnh sang JPG rồi chọn lại.';
const passyUnreadableNotice =
    'Có ảnh chưa mở được nên chưa thêm. Hãy chọn ảnh khác hoặc chụp lại.';

FileOptions passyUploadOptions(String mime) =>
    FileOptions(contentType: mime, cacheControl: passyCacheSeconds);

Future<PassyMediaFile?> capturePassyMedia() async {
  final bytes = await capturePassyPhoto();
  if (bytes == null) return null;
  // The in-app camera (web) and the system camera (apps) both hand back an
  // already sized and compressed photo with no EXIF, so it is not encoded again.
  final mime = listingImageMime(bytes);
  if (mime != null && bytes.length <= passyStoredImageLimit) {
    return (bytes: bytes, mime: mime);
  }
  final photo = await preparePassyPhoto(bytes);
  if (photo == null) throw const FormatException('Chưa đọc được ảnh vừa chụp, hãy chụp lại.');
  return photo;
}

// iPhone HEIC/AVIF photos share the "ftyp" header with MP4 videos.
bool _passyHeifPhoto(Uint8List bytes) {
  if (bytes.length < 12) return false;
  final brand = String.fromCharCodes(bytes.sublist(8, 12));
  return const {'heic', 'heix', 'hevc', 'heim', 'heis', 'hevm', 'hevs', 'mif1', 'msf1', 'avif', 'avis'}
      .contains(brand);
}

String? _passyVideoMime(Uint8List bytes) => _passyHeifPhoto(bytes) ? null : switch (bytes) {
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
        fileOptions: passyUploadOptions(media.mime),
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
  } catch (failure, trace) { reportPassyError(failure, trace, 'passy_media:152');
    if (context.mounted) notice(context, 'Chưa mở được tệp.');
  }
}

/// Picks photos (and, unless [imagesOnly], at most videos) and prepares every
/// photo with [preparePassyPhoto]. [skipped] is true when something could not
/// be used; [notice] then says why in a sentence the app can show as is.
Future<({List<PassyMediaFile> files, bool skipped, String? notice})> pickMixedPassyMedia({
  required int limit,
  bool imagesOnly = false,
  int edge = passyPhotoEdge,
}) async {
  final picker = ImagePicker();
  // On the web Passy encodes once itself (passy-photo.js); letting the picker
  // resize first would encode every photo twice and blur it.
  final maxWidth = kIsWeb ? null : edge.toDouble();
  final quality = kIsWeb ? null : 82;
  final List<XFile> chosen;
  if (imagesOnly && limit == 1) {
    // pickMultiImage expects a limit of at least 2.
    final one = await picker.pickImage(
      source: ImageSource.gallery, maxWidth: maxWidth, imageQuality: quality);
    chosen = [if (one != null) one];
  } else if (imagesOnly) {
    chosen = await picker.pickMultiImage(limit: limit, maxWidth: maxWidth, imageQuality: quality);
  } else {
    chosen = await picker.pickMultipleMedia(limit: limit, maxWidth: maxWidth, imageQuality: quality);
  }
  final accepted = <PassyMediaFile>[];
  String? notice;
  for (final file in chosen.take(limit)) {
    final size = await file.length();
    final declaredVideo = file.mimeType?.startsWith('video/') ?? false;
    if (declaredVideo && (imagesOnly || size > 20 * 1024 * 1024)) {
      notice ??= imagesOnly
          ? 'Ở đây chỉ nhận ảnh, video chưa được thêm.'
          : 'Video tối đa 20 MB, hãy cắt ngắn video rồi chọn lại.';
      continue;
    }
    if (size > _passyReadableLimit) {
      notice ??= passyUnreadableNotice;
      continue;
    }
    final bytes = await file.readAsBytes();
    final video = imagesOnly || listingImageMime(bytes) != null ? null : _passyVideoMime(bytes);
    if (video != null) {
      if (bytes.length > 20 * 1024 * 1024) {
        notice ??= 'Video tối đa 20 MB, hãy cắt ngắn video rồi chọn lại.';
      } else {
        accepted.add((bytes: bytes, mime: video));
      }
      continue;
    }
    try {
      final photo = await preparePassyPhoto(bytes, edge: edge);
      if (photo == null) {
        notice ??= passyUnreadableNotice;
      } else {
        accepted.add(photo);
      }
    } on PassyPhotoException {
      notice = passyHeicNotice;
    }
  }
  return (files: accepted, skipped: notice != null, notice: notice);
}

/// The image type of [bytes] from its first bytes, or null if unsupported.
String? listingImageMime(Uint8List bytes) => switch (bytes) {
  [0xff, 0xd8, 0xff, ...] => 'image/jpeg',
  [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, ...] => 'image/png',
  [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] => 'image/webp',
  _ => null,
};
