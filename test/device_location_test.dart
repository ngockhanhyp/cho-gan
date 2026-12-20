import 'dart:async';

import 'package:cho_gan/device_location.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

Position _at(DateTime time) => Position(
      latitude: 21.03, longitude: 105.85, timestamp: time, accuracy: 900,
      altitude: 0, altitudeAccuracy: 0, heading: 0, headingAccuracy: 0, speed: 0, speedAccuracy: 0);

class _FakeLocation extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  bool serviceOn = true;
  LocationPermission permission = LocationPermission.whileInUse;
  Position? last;
  LocationAccuracyStatus accuracyStatus = LocationAccuracyStatus.reduced;
  LocationAccuracy? askedAccuracy;
  final stream = StreamController<Position>.broadcast();
  int listeners = 0, cancels = 0;

  _FakeLocation() {
    stream.onListen = () => listeners++;
    stream.onCancel = () => cancels++;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => serviceOn;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async => permission;
  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => last;
  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracyStatus;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    askedAccuracy = locationSettings?.accuracy;
    return stream.stream;
  }
}

void main() {
  late _FakeLocation fake;
  setUp(() => GeolocatorPlatform.instance = fake = _FakeLocation());

  test('A recent last-known position answers at once, without waiting for a fix', () async {
    fake.last = _at(DateTime.now().subtract(const Duration(minutes: 1)));
    final fix = await DeviceLocationRequest().locate();
    expect(fix, same(fake.last));
    expect(fake.listeners, 0);
  });

  test('With no fix, the request gives up after its limit and stops listening', () async {
    final request = DeviceLocationRequest(limit: const Duration(milliseconds: 50));
    await expectLater(request.locate(), throwsA(isA<TimeoutException>()));
    expect(fake.cancels, 1);
  });

  test('With no fix, an older last-known position is better than nothing', () async {
    fake.last = _at(DateTime.now().subtract(const Duration(hours: 3)));
    final fix = await DeviceLocationRequest(limit: const Duration(milliseconds: 50)).locate();
    expect(fix, same(fake.last));
  });

  test('A fix from the device ends the request', () async {
    final pending = DeviceLocationRequest().locate();
    await Future<void>.delayed(Duration.zero);
    final fresh = _at(DateTime.now());
    fake.stream.add(fresh);
    expect(await pending, same(fresh));
    expect(fake.cancels, 1);
  });

  test('Leaving the screen cancels the location request', () async {
    final request = DeviceLocationRequest();
    unawaited(request.locate());
    await Future<void>.delayed(Duration.zero);
    expect(fake.listeners, 1);
    request.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(fake.cancels, 1);
    expect(request.cancelled, isTrue);
  });

  test('Location off or blocked is reported, not waited on', () async {
    fake.serviceOn = false;
    await expectLater(DeviceLocationRequest().locate(),
        throwsA(isA<DeviceLocationUnavailable>().having((e) => e.settings, 'settings', true)));
    fake.serviceOn = true;
    fake.permission = LocationPermission.denied;
    await expectLater(DeviceLocationRequest().locate(),
        throwsA(isA<DeviceLocationUnavailable>().having((e) => e.settings, 'settings', false)));
  });

  test('A map pin asks for high accuracy only when precise location is allowed', () async {
    final approximate = DeviceLocationRequest(precise: true);
    unawaited(approximate.locate());
    await Future<void>.delayed(Duration.zero);
    expect(fake.askedAccuracy, LocationAccuracy.medium);
    approximate.cancel();

    fake.accuracyStatus = LocationAccuracyStatus.precise;
    final exact = DeviceLocationRequest(precise: true);
    unawaited(exact.locate());
    await Future<void>.delayed(Duration.zero);
    expect(fake.askedAccuracy, LocationAccuracy.high);
    exact.cancel();
  });

  test('With precise location, a rough last-known position is not reused', () async {
    fake.accuracyStatus = LocationAccuracyStatus.precise;
    fake.last = _at(DateTime.now().subtract(const Duration(minutes: 1))); // 900 m
    final pending = DeviceLocationRequest(precise: true).locate();
    await Future<void>.delayed(Duration.zero);
    expect(fake.listeners, 1);
    final fresh = _at(DateTime.now());
    fake.stream.add(fresh);
    expect(await pending, same(fresh));
  });
}
