import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

class NetworkWatch extends ChangeNotifier {
  NetworkWatch._();

  static const _unmetered = {ConnectivityResult.wifi, ConnectivityResult.ethernet};

  bool onWifi = true;

  static Future<NetworkWatch> start() async {
    final watch = NetworkWatch._();
    if (kIsWeb) return watch;
    try {
      final connectivity = Connectivity();
      watch._apply(await connectivity.checkConnectivity());
      connectivity.onConnectivityChanged.listen(watch._apply);
    } catch (error) {
      debugPrint('Connectivity unavailable: $error');
    }
    return watch;
  }

  void _apply(List<ConnectivityResult> results) {
    final value = results.any(_unmetered.contains);
    if (value == onWifi) return;
    onWifi = value;
    notifyListeners();
  }
}
