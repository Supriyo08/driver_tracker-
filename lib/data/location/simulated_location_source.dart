import 'dart:math';

import 'location_source.dart';

/// Emits a plausible driving path (~15 m steps with gentle turns) on a timer.
/// Useful on emulators and for demos without walking around.
class SimulatedLocationSource implements LocationSource {
  SimulatedLocationSource({
    this.interval = const Duration(seconds: 2),
    this.startLatitude = 22.5726,
    this.startLongitude = 88.3639,
    Random? random,
  }) : _random = random ?? Random();

  final Duration interval;
  final double startLatitude;
  final double startLongitude;
  final Random _random;

  double? _lastLat;
  double? _lastLng;

  @override
  Future<void> ensureReady() async {}

  @override
  Stream<LocationFix> watch() {
    var lat = _lastLat ?? startLatitude;
    var lng = _lastLng ?? startLongitude;
    var heading = _random.nextDouble() * 2 * pi;
    const step = 0.00015; // roughly 15 metres

    return Stream.periodic(interval, (_) {
      heading += (_random.nextDouble() - 0.5) * 0.6;
      lat += step * cos(heading);
      lng += step * sin(heading);
      _lastLat = lat;
      _lastLng = lng;
      return LocationFix(
        latitude: lat,
        longitude: lng,
        accuracy: 5 + _random.nextDouble() * 10,
        timestamp: DateTime.now().toUtc(),
      );
    });
  }
}
