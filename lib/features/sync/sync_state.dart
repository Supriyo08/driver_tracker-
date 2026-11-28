import 'package:equatable/equatable.dart';

import '../../sync/sync_service.dart';

class SyncState extends Equatable {
  const SyncState({
    this.snapshot = const SyncSnapshot(),
    this.pendingCount = 0,
  });

  final SyncSnapshot snapshot;
  final int pendingCount;

  bool get isOnline => snapshot.isOnline;
  bool get isSyncing => snapshot.isSyncing;

  SyncState copyWith({SyncSnapshot? snapshot, int? pendingCount}) => SyncState(
        snapshot: snapshot ?? this.snapshot,
        pendingCount: pendingCount ?? this.pendingCount,
      );

  @override
  List<Object?> get props => [snapshot, pendingCount];
}
