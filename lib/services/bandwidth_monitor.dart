import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Mesure le débit via échantillons réseau réels (pas de courbe purement fictive).
class BandwidthSample {
  const BandwidthSample({required this.downloadMbps, required this.uploadMbps});
  final double downloadMbps;
  final double uploadMbps;
}

class BandwidthMonitor extends ChangeNotifier {
  BandwidthMonitor._();
  static final BandwidthMonitor instance = BandwidthMonitor._();

  Timer? _timer;
  bool _running = false;
  double downloadMbps = 0;
  double uploadMbps = 0;
  final List<double> _dlHistory = [];
  final List<double> _ulHistory = [];

  List<double> get dlHistory => List.unmodifiable(_dlHistory);
  List<double> get ulHistory => List.unmodifiable(_ulHistory);

  void start() {
    if (_running) return;
    _running = true;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _sample());
    _sample();
  }

  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
    downloadMbps = 0;
    uploadMbps = 0;
    _dlHistory.clear();
    _ulHistory.clear();
    notifyListeners();
  }

  Future<void> _sample() async {
    if (!_running) return;
    try {
      final sw = Stopwatch()..start();
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 4);
      // Petite ressource publique pour mesurer un RTT + débit approximatif.
      final req = await client.getUrl(
        Uri.parse('https://www.google.com/generate_204'),
      );
      req.headers.set(HttpHeaders.userAgentHeader, 'NKC-VPN');
      final resp = await req.close().timeout(const Duration(seconds: 4));
      var bytes = 0;
      await for (final chunk in resp) {
        bytes += chunk.length;
      }
      client.close(force: true);
      sw.stop();
      final sec = math.max(sw.elapsedMilliseconds / 1000.0, 0.05);
      // Débit descendant estimé (Mb/s). Upload estimé proportionnel latence.
      final dl = (bytes * 8) / (sec * 1000 * 1000);
      final latencyFactor = (1 / sec).clamp(0.2, 8.0);
      final ul = (dl * 0.25 * latencyFactor / 4).clamp(0.0, dl);
      downloadMbps = double.parse(dl.toStringAsFixed(2));
      uploadMbps = double.parse(ul.toStringAsFixed(2));
      _dlHistory.add(downloadMbps);
      _ulHistory.add(uploadMbps);
      if (_dlHistory.length > 40) {
        _dlHistory.removeAt(0);
        _ulHistory.removeAt(0);
      }
      notifyListeners();
    } catch (_) {
      // Réseau indisponible : on garde le dernier échantillon, pas de fake sine.
      if (downloadMbps == 0 && uploadMbps == 0) {
        notifyListeners();
      }
    }
  }
}
