import 'package:flutter/foundation.dart';

import '../models.dart';
import 'fall_detector.dart';
import 'fall_windower.dart';

/// Holds the ONE currently loaded model and feeds it live watch data.
class FallPipeline extends ChangeNotifier {
  FallDetector? _det;
  final FallWindower windower = FallWindower();

  FallModelKind? kind; // currently loaded model (null = none)
  bool loading = false;
  bool liveEnabled = false;
  String? error;

  double? lastScore;
  double? lastPeakG;
  DateTime? lastRun;
  int windowsScored = 0;
  int windowsSkipped = 0;
  int falls = 0;
  List<SelfTestRow> selfTest = [];
  bool _busy = false;

  /// Called when the loaded model says "fall". Wire this to your alarm.
  void Function(double score)? onFall;

  /// Unloads the previous model, then loads [k]. Never two at once.
  Future<void> select(FallModelKind k) async {
    if (loading) return;
    loading = true;
    error = null;
    selfTest = [];
    notifyListeners();
    try {
      final old = _det;
      _det = null;
      kind = null;
      await old?.dispose();
      _det = await FallDetector.load(k);
      kind = k;
    } catch (e) {
      error = 'Could not load ${kFallModels[k]!.label}: $e';
    }
    windower.reset();
    loading = false;
    notifyListeners();
  }

  Future<void> unload() async {
    final old = _det;
    _det = null;
    kind = null;
    liveEnabled = false;
    await old?.dispose();
    notifyListeners();
  }

  void setLive(bool v) {
    liveEnabled = v;
    windower.reset();
    notifyListeners();
  }

  /// Call for every IMU packet received from the watch.
  void addSample(ImuSample s) {
    if (!liveEnabled || _det == null) return;
    final w = windower.add(s.axG, s.ayG, s.azG, s.gxDps, s.gyDps, s.gzDps,
        seq: s.seq);
    if (w != null) _score(w);
  }

  Future<void> _score(FallWindow w) async {
    final det = _det;
    if (det == null) return;
    if (_busy) {
      windowsSkipped++;
      return;
    }
    _busy = true;
    try {
      final s = await det.score(w.data);
      lastScore = s;
      lastPeakG = w.peakG;
      lastRun = DateTime.now();
      windowsScored++;
      if (det.isFall(s)) {
        falls++;
        onFall?.call(s);
      }
      error = null;
    } catch (e) {
      error = 'Inference failed: $e';
    }
    _busy = false;
    notifyListeners();
  }

  Future<void> runSelfTest() async {
    final det = _det;
    if (det == null) return;
    try {
      selfTest = await det.selfTest();
      error = null;
    } catch (e) {
      selfTest = [];
      error = 'Self-test failed: $e';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _det?.dispose();
    super.dispose();
  }
}
