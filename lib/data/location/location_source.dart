/// A raw position reading from a [LocationSource].
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.timestamp,
    this.accuracy,
  });

  final double latitude;
  final double longitude;
  final double? accuracy;
  final DateTime timestamp;
}

class LocationPermissionException implements Exception {
  const LocationPermissionException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Anything that can produce a stream of location fixes: the device GPS,
/// a simulator, or (later) a native background-location engine.
abstract interface class LocationSource {
  /// Checks services and permissions. Throws [LocationPermissionException].
  Future<void> ensureReady();

  /// Fixes are emitted while the stream is listened to; cancel to stop.
  Stream<LocationFix> watch();
}
