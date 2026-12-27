import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app_state.dart';

class LibraryWatch with WidgetsBindingObserver {
  LibraryWatch(this.app);

  static const _interval = Duration(seconds: 30);
  static const _inactiveStates = {AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.detached};

  final AppState app;
  Timer? _timer;
  String? _fingerprint;
  int _seenVersion = 0;
  bool _active = true;
  bool _checking = false;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    app.addListener(_onStateChanged);
    _timer = Timer.periodic(_interval, (_) => check());
    check();
  }

  void dispose() {
    _timer?.cancel();
    app.removeListener(_onStateChanged);
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = !_inactiveStates.contains(state);
    if (state == AppLifecycleState.resumed) check();
  }

  void _onStateChanged() {
    if (!app.online) {
      _fingerprint = null;
    } else if (_fingerprint == null) {
      check();
    }
  }

  Future<void> check() async {
    if (_checking || !_active || !app.online) return;
    _checking = true;
    try {
      final client = app.client;
      if (await client.findDiscover() && app.online) app.libraryChanged();
      final fingerprint = await client.libraryFingerprint();
      final changedHere = app.libraryVersion != _seenVersion;
      final changedElsewhere = _fingerprint != null && fingerprint != _fingerprint;
      _fingerprint = fingerprint;
      _seenVersion = app.libraryVersion;
      if (changedElsewhere && !changedHere) {
        app.libraryChanged();
        _seenVersion = app.libraryVersion;
      }
    } catch (error) {
      debugPrint('Library check failed: $error');
    } finally {
      _checking = false;
    }
  }
}
