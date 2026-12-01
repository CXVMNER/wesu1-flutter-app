import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:executorch_flutter/executorch_flutter.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Only ONE model is loaded at a time (see FallPipeline.select).
enum FallModelKind { forest, cnn }

class FallModelSpec {
  const FallModelSpec({
    required this.label,
    required this.asset,
    required this.threshold,
    required this.gyroFromDps,
    required this.note,
  });

  final String label;
  final String asset;

  /// score >= threshold  ->  fall.
  final double threshold;

  /// The app always hands the detector acc in g and gyro in deg/s.
  /// This factor converts deg/s into the unit the model was trained with.
  final double gyroFromDps;
  final String note;
}

const double _degToRad = 0.017453292519943295;

const Map<FallModelKind, FallModelSpec> kFallModels = {
  // fall_forest.pte: 30-tree forest. The raw (1,6,150) window goes in, the
  // 10 features (acc/gyro magnitude stats, post-impact stats) are computed
  // INSIDE the model, output is one probability. Gyro is in deg/s.
  FallModelKind.forest: FallModelSpec(
    label: 'Random forest',
    asset: 'assets/models/fall_forest.pte',
    threshold: 0.5, // PLACEHOLDER - use the threshold chosen in your notebook
    gyroFromDps: 1.0,
    note: 'fall_forest.pte, acc in g, gyro in deg/s',
  ),
  // fallnet.pt is only a weights file (state_dict). It cannot run until it
  // is exported to fallnet.pte. Put that file in assets/models/ and it works.
  FallModelKind.cnn: FallModelSpec(
    label: '1D CNN',
    asset: 'assets/models/fallnet.pte',
    threshold: 0.137, // from fallnet.pt metadata
    gyroFromDps: _degToRad, // fallnet.pt metadata says gyro in rad/s
    note: 'needs fallnet.pte (export not done yet); metadata also lists '
        'acc_scale/gyro_scale = 3.0 - check whether that is inside the model',
  ),
};

class SelfTestRow {
  SelfTestRow(this.name, this.expected, this.actual, this.tolerance);
  final String name;
  final double expected;
  final double actual;
  final double tolerance;
  bool get ok => (expected - actual).abs() <= tolerance;
}

class FallDetector {
  FallDetector._(this.kind, this.spec, this._model);

  static const int channels = 6;
  static const int samples = 150;

  final FallModelKind kind;
  final FallModelSpec spec;
  final ExecuTorchModel _model;

  static Future<String> _materializeAsset(String assetPath) async {
    final byteData = await rootBundle.load(assetPath);
    final fileName = assetPath.split('/').last;
    final file = File('${Directory.systemTemp.path}/$fileName');
    await file.writeAsBytes(
      byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      ),
      flush: true,
    );
    return file.path;
  }

  static Future<FallDetector> load(FallModelKind kind) async {
    final spec = kFallModels[kind]!;
    final modelPath = await _materializeAsset(spec.asset);
    final model = await ExecuTorchModel.load(modelPath);
    return FallDetector._(kind, spec, model);
  }

  /// [window] = 6 x 150 floats, channel-major:
  ///   ax[0..149], ay[0..149], az[0..149], gx[...], gy[...], gz[...]
  /// acc in g, gyro in deg/s. Returns the raw model output.
  Future<double> score(Float32List window) async {
    if (window.length != channels * samples) {
      throw ArgumentError('Expected ${channels * samples} floats, '
          'got ${window.length}');
    }
    final input = Float32List.fromList(window); // copy, offset 0
    if (spec.gyroFromDps != 1.0) {
      for (var i = 3 * samples; i < 6 * samples; i++) {
        input[i] = input[i] * spec.gyroFromDps;
      }
    }
    final tensor = TensorData(
      shape: const [1, channels, samples],
      dataType: TensorType.float32,
      data: input.buffer.asUint8List(),
    );
    final outputs = await _model.forward([tensor]);
    final bytes = outputs.first.data;
    return ByteData.sublistView(bytes).getFloat32(0, Endian.little);
  }

  bool isFall(double score) => score >= spec.threshold;

  /// Runs the bundled windows and compares with the expected values that
  /// were computed from the weights inside fall_forest.pt.
  Future<List<SelfTestRow>> selfTest() async {
    if (kind != FallModelKind.forest) {
      throw StateError('Test vectors exist only for the forest model.');
    }
    final raw = await rootBundle
        .loadString('assets/models/fall_forest_testvectors.json');
    final vectors = (jsonDecode(raw)['vectors'] as List).cast();
    final rows = <SelfTestRow>[];
    for (final v in vectors) {
      final w = Float32List.fromList(
          (v['window'] as List).map((e) => (e as num).toDouble()).toList());
      final actual = await score(w);
      // 0.07 ~ two trees flipping because of float rounding (1 tree = 0.033)
      rows.add(SelfTestRow(
          v['name'] as String, (v['expected'] as num).toDouble(), actual, 0.07));
    }
    return rows;
  }

  Future<void> dispose() => _model.dispose();
}
