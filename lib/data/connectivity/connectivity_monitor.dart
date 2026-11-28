import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Reports whether the device has a network connection.
///
/// Note: having a network interface does not prove the backend is reachable
/// (captive portals, dead Wi-Fi). The sync layer therefore treats "online"
/// only as a hint to try, and still handles upload failures with retries.
abstract interface class ConnectivityMonitor {
  Future<bool> get isOnline;
  Stream<bool> get onStatusChange;
}

class ConnectivityPlusMonitor implements ConnectivityMonitor {
  ConnectivityPlusMonitor([Connectivity? connectivity])
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<bool> get isOnline async =>
      _hasNetwork(await _connectivity.checkConnectivity());

  @override
  Stream<bool> get onStatusChange =>
      _connectivity.onConnectivityChanged.map(_hasNetwork).distinct();

  static bool _hasNetwork(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);
}

/// Wraps a real monitor and adds a "simulate offline" switch for demos, so
/// offline behaviour can be shown without toggling airplane mode.
class OverridableConnectivityMonitor implements ConnectivityMonitor {
  OverridableConnectivityMonitor(this._inner);

  final ConnectivityMonitor _inner;
  final _controller = StreamController<bool>.broadcast();
  StreamSubscription<bool>? _innerSub;

  bool _innerOnline = true;
  bool _forcedOffline = false;

  bool get forcedOffline => _forcedOffline;
  bool get _effective => _innerOnline && !_forcedOffline;

  @override
  Future<bool> get isOnline async {
    _listenToInner();
    _innerOnline = await _inner.isOnline;
    return _effective;
  }

  @override
  Stream<bool> get onStatusChange {
    _listenToInner();
    return _controller.stream;
  }

  void setForcedOffline(bool value) {
    if (value == _forcedOffline) return;
    final before = _effective;
    _forcedOffline = value;
    if (_effective != before) _controller.add(_effective);
  }

  void _listenToInner() {
    _innerSub ??= _inner.onStatusChange.listen((online) {
      final before = _effective;
      _innerOnline = online;
      if (_effective != before) _controller.add(_effective);
    });
  }

  Future<void> dispose() async {
    await _innerSub?.cancel();
    await _controller.close();
  }
}
