import '../../domain/location_record.dart';

/// Ids the server confirmed it has stored (newly or previously).
class UploadResult {
  const UploadResult(this.acceptedIds);
  final Set<String> acceptedIds;
}

class SyncApiException implements Exception {
  const SyncApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Backend contract for uploading location batches.
///
/// The server must be idempotent on [LocationRecord.id]: a record it already
/// has is acknowledged again, not stored twice. Retries after a lost response
/// are then safe.
abstract interface class LocationApi {
  /// Throws [SyncApiException] when the request fails or its outcome is unknown.
  Future<UploadResult> upload(List<LocationRecord> records);
}
