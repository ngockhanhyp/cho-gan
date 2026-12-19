import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'error_report.dart';

Future<Uint8List?> listingVideoPoster(Uint8List bytes, String mime) async {
  try {
    return await const MethodChannel('passy/video')
        .invokeMethod<Uint8List>('poster', bytes)
        .timeout(const Duration(seconds: 12));
  } catch (failure, trace) { reportPassyError(failure, trace, 'listing_video_stub:11');
    // Unsupported codecs can still be listed with a separate cover photo.
    return null;
  }
}

/// In-app video for Android: shows the poster, plays on tap (muted autoplay is
/// avoided so the feed does not use data unasked), tap again to pause.
/// The listing gallery's own PageView handles swiping between photos.
class ListingVideo extends StatefulWidget {
  const ListingVideo({
    super.key,
    required this.url,
    required this.poster,
    required this.onSwipe,
  });
  final String url, poster;
  final ValueChanged<int> onSwipe;

  @override
  State<ListingVideo> createState() => _ListingVideoState();
}

class _ListingVideoState extends State<ListingVideo> {
  VideoPlayerController? _controller;
  bool _failed = false;

  Future<void> _start() async {
    final existing = _controller;
    if (existing != null) {
      existing.value.isPlaying ? await existing.pause() : await existing.play();
      return;
    }
    final controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    setState(() => _controller = controller);
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.play();
    } catch (failure, trace) { reportPassyError(failure, trace, 'listing_video_stub:50');
      if (mounted) setState(() => _failed = true);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _failed ? null : _start,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          if (!ready && widget.poster.isNotEmpty)
            Image.network(widget.poster, fit: BoxFit.cover),
          if (ready)
            Center(
              child: AspectRatio(
                aspectRatio: controller.value.aspectRatio,
                child: VideoPlayer(controller),
              ),
            ),
          if (ready)
            Align(
              alignment: Alignment.bottomCenter,
              child: VideoProgressIndicator(controller, allowScrubbing: true),
            ),
          if (_failed)
            const Center(
              child: Text('Chưa phát được video.', style: TextStyle(color: Colors.white)),
            )
          else if (controller == null)
            const _PlayBadge()
          else
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: controller,
              builder: (_, value, _) => !value.isInitialized
                  ? const Center(child: CircularProgressIndicator(color: Colors.white))
                  : value.isPlaying
                      ? const SizedBox.shrink()
                      : const _PlayBadge(),
            ),
        ],
      ),
    );
  }
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge();

  @override
  Widget build(BuildContext context) => const Center(
    child: CircleAvatar(
      radius: 30,
      backgroundColor: Colors.black54,
      child: Icon(Icons.play_arrow, color: Colors.white, size: 36),
    ),
  );
}
