import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/location/location_source.dart';
import '../../data/location_repository.dart';
import 'tracking_state.dart';

class TrackingCubit extends Cubit<TrackingState> {
  TrackingCubit({
    required LocationRepository repository,
    required LocationSource deviceSource,
    required LocationSource simulatedSource,
    bool useSimulation = true,
  })  : _repository = repository,
        _deviceSource = deviceSource,
        _simulatedSource = simulatedSource,
        super(TrackingState(useSimulation: useSimulation)) {
    _recordsSub = _repository.watchRecent().listen((records) {
      if (!isClosed) emit(state.copyWith(records: records));
    });
  }

  final LocationRepository _repository;
  final LocationSource _deviceSource;
  final LocationSource _simulatedSource;

  StreamSubscription<Object?>? _recordsSub;
  StreamSubscription<LocationFix>? _fixSub;

  Future<void> start() async {
    if (state.status != TrackingStatus.stopped) return;
    emit(state.copyWith(status: TrackingStatus.starting, clearError: true));

    final source = state.useSimulation ? _simulatedSource : _deviceSource;
    try {
      await source.ensureReady();
    } on LocationPermissionException catch (e) {
      if (!isClosed) {
        emit(state.copyWith(
          status: TrackingStatus.stopped,
          errorMessage: e.message,
        ));
      }
      return;
    }
    if (isClosed) return;

    _fixSub = source.watch().listen(
      _onFix,
      onError: (Object e) {
        if (!isClosed) emit(state.copyWith(errorMessage: 'Location error: $e'));
      },
    );
    emit(state.copyWith(status: TrackingStatus.tracking));
  }

  Future<void> stop() async {
    await _fixSub?.cancel();
    _fixSub = null;
    if (!isClosed) emit(state.copyWith(status: TrackingStatus.stopped));
  }

  void setUseSimulation(bool value) {
    if (state.status != TrackingStatus.stopped) return;
    emit(state.copyWith(useSimulation: value));
  }

  Future<void> _onFix(LocationFix fix) async {
    try {
      await _repository.saveFix(fix);
    } on Object catch (e) {
      if (!isClosed) {
        emit(state.copyWith(errorMessage: 'Could not save location: $e'));
      }
    }
  }

  @override
  Future<void> close() async {
    await _fixSub?.cancel();
    await _recordsSub?.cancel();
    return super.close();
  }
}
