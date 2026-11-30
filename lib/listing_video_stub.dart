import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

Future<Uint8List?> listingVideoPoster(Uint8List bytes, String mime) async =>
    null;

class ListingVideo extends StatelessWidget {
  const ListingVideo({
    super.key,
    required this.url,
    required this.poster,
    required this.onSwipe,
  });
  final String url, poster;
  final ValueChanged<int> onSwipe;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (poster.isNotEmpty) Image.network(poster, fit: BoxFit.cover),
      Center(
        child: FilledButton.icon(
          onPressed: () =>
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Phát video'),
        ),
      ),
    ],
  );
}
