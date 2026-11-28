import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/location_repository.dart';
import '../../sync/sync_service.dart';
import 'sync_state.dart';

/// Presents sync status to the UI. All sync logic lives in [SyncService];
/// this cubit only merges its snapshots with the pending-record count.
class SyncCubit extends Cubit<SyncState> {
  SyncCubit({
    required SyncService service,
    required LocationRepository repository,
  })  : _service = service,
        super(SyncState(snapshot: service.snapshot)) {
    _snapshotSub = service.snapshots.listen((s) {
      if (!isClosed) emit(state.copyWith(snapshot: s));
    });
    _countSub = repository.watchPendingCount().listen((count) {
      if (!isClosed) emit(state.copyWith(pendingCount: count));
    });
  }

  final SyncService _service;
  StreamSubscription<SyncSnapshot>? _snapshotSub;
  StreamSubscription<int>? _countSub;

  /// Manual "sync now": skips backoff and tries everything pending.
  Future<void> syncNow() => _service.syncNow(ignoreBackoff: true);

  @override
  Future<void> close() async {
    await _snapshotSub?.cancel();
    await _countSub?.cancel();
    return super.close();
  }
}
