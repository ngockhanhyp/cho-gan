import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Thrown when the device's location service is off or Passy may not read
/// the location. [settings] means only the system settings can change it.
class DeviceLocationUnavailable implements Exception {
  const DeviceLocationUnavailable(this.reason, {this.settings = false});
  final String reason;
  final bool settings;
  @override
  String toString() => 'DeviceLocationUnavailable($reason)';
}

/// One request for the device's position that the screen asking for it can
/// cancel, so leaving the screen also stops the location request.
///
/// By default it asks for balanced accuracy (network and Wi-Fi), answers at
/// once with a recent last-known position, and gives up after [limit].
///
/// With [precise] (placing a pin on a map), it asks for high accuracy when
/// the person allowed precise location, and only reuses a last-known
/// position that is already precise. Someone who allowed only approximate
/// location gets the balanced request, as before.
class DeviceLocationRequest {
  DeviceLocationRequest({this.limit = const Duration(seconds: 12), this.precise = false});
  final Duration limit;
  final bool precise;

  StreamSubscription<Position>? _subscription;
  Timer? _timer;
  bool _cancelled = false;

  bool get cancelled => _cancelled;

  /// Stops the request. A pending [locate] then never completes, which is
  /// what a screen that has closed wants.
  void cancel() {
    _cancelled = true;
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
  }

  Future<Position> locate() async {
    if (kIsWeb) {
      // The browser asks for permission itself and has its own timeout.
      return Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
            accuracy: precise ? LocationAccuracy.high : LocationAccuracy.medium, timeLimit: limit),
      );
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const DeviceLocationUnavailable('service_off', settings: true);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const DeviceLocationUnavailable('blocked', settings: true);
    }
    if (permission == LocationPermission.denied) {
      throw const DeviceLocationUnavailable('denied');
    }
    final highAccuracy = precise && await _preciseAllowed();
    final last = await _lastKnown();
    if (last != null &&
        DateTime.now().difference(last.timestamp) < const Duration(minutes: 5) &&
        (!highAccuracy || last.accuracy <= 50)) {
      return last;
    }
    if (_cancelled) return Completer<Position>().future;
    final result = Completer<Position>();
    _timer = Timer(limit, () {
      unawaited(_subscription?.cancel());
      _subscription = null;
      if (result.isCompleted) return;
      // A last-known position, even an older one, beats no answer.
      if (last != null) {
        result.complete(last);
      } else {
        result.completeError(TimeoutException('No position within $limit', limit));
      }
    });
    _subscription = Geolocator.getPositionStream(
      locationSettings: LocationSettings(
          accuracy: highAccuracy ? LocationAccuracy.high : LocationAccuracy.medium),
    ).listen((position) {
      _timer?.cancel();
      unawaited(_subscription?.cancel());
      _subscription = null;
      if (!result.isCompleted) result.complete(position);
    }, onError: (Object error, StackTrace stack) {
      _timer?.cancel();
      _subscription = null;
      if (!result.isCompleted) {
        if (last != null) {
          result.complete(last);
        } else {
          result.completeError(error, stack);
        }
      }
    });
    return result.future;
  }

  Future<bool> _preciseAllowed() async {
    try {
      return await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.precise;
    } catch (_) {
      return false;
    }
  }

  Future<Position?> _lastKnown() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }
}

/// The device's position, for callers that cannot cancel the request.
Future<Position> currentDevicePosition({
  Duration limit = const Duration(seconds: 12),
  bool precise = false,
}) =>
    DeviceLocationRequest(limit: limit, precise: precise).locate();
