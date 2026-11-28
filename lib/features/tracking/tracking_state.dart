import 'package:equatable/equatable.dart';

import '../../domain/location_record.dart';

enum TrackingStatus { stopped, starting, tracking }

class TrackingState extends Equatable {
  const TrackingState({
    this.status = TrackingStatus.stopped,
    this.useSimulation = true,
    this.records = const [],
    this.errorMessage,
  });

  final TrackingStatus status;
  final bool useSimulation;

  /// Most recent records, newest first.
  final List<LocationRecord> records;
  final String? errorMessage;

  bool get isTracking => status == TrackingStatus.tracking;

  TrackingState copyWith({
    TrackingStatus? status,
    bool? useSimulation,
    List<LocationRecord>? records,
    String? errorMessage,
    bool clearError = false,
  }) {
    return TrackingState(
      status: status ?? this.status,
      useSimulation: useSimulation ?? this.useSimulation,
      records: records ?? this.records,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [status, useSimulation, records, errorMessage];
}
