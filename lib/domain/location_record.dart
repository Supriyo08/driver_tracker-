import 'package:equatable/equatable.dart';

/// Upload state of a captured location.
///
/// A record that failed to upload is still [pending]; its [LocationRecord.attempts],
/// [LocationRecord.lastError] and [LocationRecord.nextAttemptAt] describe the retry state.
enum SyncStatus { pending, synced }

/// A single GPS fix captured on the device.
///
/// [id] is a UUID generated at capture time and never changes. It is sent to
/// the server with every upload attempt, so the server can treat retries of
/// the same record as idempotent (store once, acknowledge every time).
class LocationRecord extends Equatable {
  const LocationRecord({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.recordedAt,
    this.accuracy,
    this.status = SyncStatus.pending,
    this.attempts = 0,
    this.nextAttemptAt,
    this.lastError,
    this.syncedAt,
  });

  final String id;
  final double latitude;
  final double longitude;
  final double? accuracy;

  /// When the fix was taken (UTC).
  final DateTime recordedAt;

  final SyncStatus status;

  /// Number of failed upload attempts so far.
  final int attempts;

  /// Earliest time the next upload attempt is allowed (backoff). Null = now.
  final DateTime? nextAttemptAt;

  final String? lastError;
  final DateTime? syncedAt;

  bool get isSynced => status == SyncStatus.synced;
  bool get isRetrying => !isSynced && attempts > 0;

  Map<String, Object?> toDbMap() => {
        'id': id,
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'recorded_at': recordedAt.toUtc().millisecondsSinceEpoch,
        'status': status.name,
        'attempts': attempts,
        'next_attempt_at': nextAttemptAt?.toUtc().millisecondsSinceEpoch,
        'last_error': lastError,
        'synced_at': syncedAt?.toUtc().millisecondsSinceEpoch,
      };

  factory LocationRecord.fromDbMap(Map<String, Object?> map) => LocationRecord(
        id: map['id']! as String,
        latitude: (map['latitude']! as num).toDouble(),
        longitude: (map['longitude']! as num).toDouble(),
        accuracy: (map['accuracy'] as num?)?.toDouble(),
        recordedAt: _utc(map['recorded_at']! as int),
        status: SyncStatus.values.byName(map['status']! as String),
        attempts: map['attempts']! as int,
        nextAttemptAt: _utcOrNull(map['next_attempt_at'] as int?),
        lastError: map['last_error'] as String?,
        syncedAt: _utcOrNull(map['synced_at'] as int?),
      );

  /// Payload sent to the backend. Sync bookkeeping stays on the device.
  Map<String, Object?> toApiJson() => {
        'id': id,
        'lat': latitude,
        'lng': longitude,
        'accuracy': accuracy,
        'recordedAt': recordedAt.toUtc().toIso8601String(),
      };

  @override
  List<Object?> get props => [
        id,
        latitude,
        longitude,
        accuracy,
        recordedAt,
        status,
        attempts,
        nextAttemptAt,
        lastError,
        syncedAt,
      ];
}

DateTime _utc(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
DateTime? _utcOrNull(int? ms) => ms == null ? null : _utc(ms);
