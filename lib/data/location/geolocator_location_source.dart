import 'package:geolocator/geolocator.dart';

import 'location_source.dart';

/// Foreground GPS tracking through the `geolocator` plugin.
class GeolocatorLocationSource implements LocationSource {
  const GeolocatorLocationSource({this.distanceFilterMeters = 10});

  /// Minimum movement before a new fix is emitted (saves battery and storage).
  final int distanceFilterMeters;

  @override
  Future<void> ensureReady() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationPermissionException(
        'Location services are turned off on this device.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationPermissionException('Location permission denied.');
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationPermissionException(
        'Location permission permanently denied. Enable it in system settings.',
      );
    }
  }

  @override
  Stream<LocationFix> watch() {
    return Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilterMeters,
      ),
    ).map(
      (p) => LocationFix(
        latitude: p.latitude,
        longitude: p.longitude,
        accuracy: p.accuracy,
        timestamp: p.timestamp.toUtc(),
      ),
    );
  }
}
