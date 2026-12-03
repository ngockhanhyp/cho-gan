import 'market_map_viewport.dart';
import 'package:flutter/widgets.dart';

const googleEmbedEnabled = false;
const interactiveMapEnabled = false;

Widget googleMarketEmbed(String query) => const SizedBox.shrink();

class InteractiveGooglePicker extends StatelessWidget {
  const InteractiveGooglePicker({
    super.key,
    required double lat,
    required double lng,
    required bool hasPoint,
    required void Function(double, double) onPoint,
  });
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Future<String?> googleAreaComponents(double lat, double lng) async => null;

class GoogleListingsMap extends StatelessWidget {
  const GoogleListingsMap({
    super.key,
    required double lat,
    required double lng,
    required double zoom,
    required String points,
    required void Function(int) onGroup,
    required void Function(double, double) onMove,
    ValueChanged<MarketMapViewport>? onViewport,
    bool preview = false,
    bool fitPins = false,
  });
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
