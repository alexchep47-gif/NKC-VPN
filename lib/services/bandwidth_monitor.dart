import 'dart:async';

import 'package:flutter/foundation.dart';

import 'vpn_service.dart';

/// Débit réel du tunnel, lu dans les compteurs Android : aucune requête de test,
/// donc aucune donnée du forfait consommée pour mesurer.
class BandwidthMonitor extends ChangeNotifier {
  BandwidthMonitor._();
  static final BandwidthMonitor instance = BandwidthMonitor._();

  static const int _maxSamples = 40;

  Timer? _timer;
  final Stopwatch _clock = Stopwatch();
  ({int received, int sent})? _previous;
  double downloadMbps = 0;
  double uploadMbps = 0;
  final List<double> _dlHistory = [];
  final List<double> _ulHistory = [];

  List<double> get dlHistory => List.unmodifiable(_dlHistory);
  List<double> get ulHistory => List.unmodifiable(_ulHistory);

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _sample());
    _sample();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _previous = null;
    _clock
      ..stop()
      ..reset();
    downloadMbps = 0;
    uploadMbps = 0;
    _dlHistory.clear();
    _ulHistory.clear();
    notifyListeners();
  }

  Future<void> _sample() async {
    final current = await VpnService.instance.trafficBytes();
    if (_timer == null || current == null) return;
    final previous = _previous;
    final seconds = _clock.elapsedMilliseconds / 1000.0;
    _previous = current;
    _clock
      ..reset()
      ..start();
    if (previous == null || seconds <= 0) return;

    double mbps(int bytes) => bytes <= 0 ? 0 : bytes * 8 / seconds / 1000000;
    downloadMbps = mbps(current.received - previous.received);
    uploadMbps = mbps(current.sent - previous.sent);
    _dlHistory.add(downloadMbps);
    _ulHistory.add(uploadMbps);
    if (_dlHistory.length > _maxSamples) {
      _dlHistory.removeAt(0);
      _ulHistory.removeAt(0);
    }
    notifyListeners();
  }
}
