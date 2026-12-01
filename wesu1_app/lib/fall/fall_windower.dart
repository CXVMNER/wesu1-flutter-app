import 'dart:math' as math;
import 'dart:typed_data';

import '../models.dart';

/// The watch appends a uint16 sequence number to bytes 12..13 of each IMU
/// packet (14 bytes total). Older 12-byte packets have none.
extension ImuSampleSeq on ImuSample {
  int? get seq => raw.length >= 14 ? (raw[12] | (raw[13] << 8)) : null;
}

class FallWindow {
  FallWindow(this.data, this.peakG);

  /// 6 x 150, channel-major, acc in g, gyro in deg/s.
  final Float32List data;
  final double peakG;
}

/// Turns the 50 Hz sample stream into 150-sample windows (3 s) for the model.
///
/// ASSUMPTION (taken from `post = acc[75:]` in the model graph): the impact
/// peak sits in the middle of the window, 75 samples before and 75 after.
/// So: when |a| crosses [triggerG] we remember the peak of the next 0.8 s,
/// wait until 75 samples after that peak have arrived, then cut the window.
/// Latency from impact to score is therefore about 1.5-2.3 s.
class FallWindower {
  FallWindower({this.triggerG = 2.0, this.cooldownSamples = 150});

  static const int len = 150;
  static const int half = 75;
  static const int _ring = 400;
  static const int _peakSearch = 40; // samples after first crossing

  double triggerG;
  int cooldownSamples;

  final Float32List _buf = Float32List(_ring * 6);
  final Float32List _last = Float32List(6);
  int _n = 0;
  int? _lastSeq;
  bool _armed = false;
  int _firstIdx = 0;
  int _peakIdx = 0;
  double _peakMag = 0;
  int _coolUntil = 0;

  /// Samples reconstructed or lost because of BLE packet gaps (statistics).
  int gapSamples = 0;

  void reset() {
    _n = 0;
    _lastSeq = null;
    _armed = false;
    _coolUntil = 0;
  }

  FallWindow? add(double ax, double ay, double az, double gx, double gy,
      double gz,
      {int? seq}) {
    FallWindow? out;
    if (seq != null) {
      final prev = _lastSeq;
      if (prev != null) {
        final d = (seq - prev) & 0xFFFF;
        if (d == 0) return null; // duplicate packet
        if (d > 1) {
          gapSamples += d - 1;
          if (d <= 4) {
            // small gap: repeat the previous sample so timing stays 50 Hz
            for (var k = 0; k < d - 1; k++) {
              out ??= _push(_last[0], _last[1], _last[2], _last[3], _last[4],
                  _last[5]);
            }
          } else {
            reset(); // big gap: timing is lost, start over
          }
        }
      }
      _lastSeq = seq;
    }
    final w = _push(ax, ay, az, gx, gy, gz);
    return out ?? w;
  }

  FallWindow? _push(
      double ax, double ay, double az, double gx, double gy, double gz) {
    final base = (_n % _ring) * 6;
    _buf[base] = ax;
    _buf[base + 1] = ay;
    _buf[base + 2] = az;
    _buf[base + 3] = gx;
    _buf[base + 4] = gy;
    _buf[base + 5] = gz;
    _last[0] = ax;
    _last[1] = ay;
    _last[2] = az;
    _last[3] = gx;
    _last[4] = gy;
    _last[5] = gz;
    final idx = _n;
    _n++;

    final mag = math.sqrt(ax * ax + ay * ay + az * az);

    if (!_armed) {
      if (mag >= triggerG && idx >= half && idx >= _coolUntil) {
        _armed = true;
        _firstIdx = idx;
        _peakIdx = idx;
        _peakMag = mag;
      }
      return null;
    }

    if (idx - _firstIdx <= _peakSearch && mag > _peakMag) {
      _peakMag = mag;
      _peakIdx = idx;
    }

    if (idx >= _peakIdx + half - 1) {
      final start = _peakIdx - half;
      final data = Float32List(6 * len);
      for (var j = 0; j < len; j++) {
        final b = ((start + j) % _ring) * 6;
        for (var c = 0; c < 6; c++) {
          data[c * len + j] = _buf[b + c];
        }
      }
      _armed = false;
      _coolUntil = idx + cooldownSamples;
      return FallWindow(data, _peakMag);
    }
    return null;
  }
}
