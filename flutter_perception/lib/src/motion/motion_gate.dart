import 'dart:typed_data';

import '../frame.dart';

class MotionResult {
  const MotionResult({required this.motion, required this.changedFraction});
  final bool motion;
  final double changedFraction;
}

/// Frame-difference motion gate. Downscales by sampling every [downscale]-th
/// pixel, compares luma against the previous frame, and reports motion when
/// the changed-pixel fraction exceeds [areaThreshold].
///
/// Mirrors frigate/motion's cheap pre-detection gate: it decides WHERE to run
/// detection, it is not a semantic detector.
class MotionGate {
  MotionGate({
    this.downscale = 4,
    this.pixelThreshold = 25,
    this.areaThreshold = 0.01,
  });

  final int downscale;
  final int pixelThreshold;
  final double areaThreshold;

  Uint8List? _previous;

  MotionResult evaluate(Frame frame) {
    final step = downscale < 1 ? 1 : downscale;
    final w = frame.width;
    final h = frame.height;
    final gw = (w + step - 1) ~/ step;
    final gh = (h + step - 1) ~/ step;
    final current = Uint8List(gw * gh);
    var i = 0;
    for (var y = 0; y < h; y += step) {
      for (var x = 0; x < w; x += step) {
        final o = (y * w + x) * 3;
        current[i++] =
            (frame.rgb[o] * 77 + frame.rgb[o + 1] * 150 + frame.rgb[o + 2] * 29) >> 8;
      }
    }
    final prev = _previous;
    _previous = current;
    if (prev == null || prev.length != current.length) {
      return const MotionResult(motion: false, changedFraction: 0);
    }
    var changed = 0;
    for (var k = 0; k < current.length; k++) {
      if (current[k] > prev[k]
          ? current[k] - prev[k] > pixelThreshold
          : prev[k] - current[k] > pixelThreshold) {
        changed++;
      }
    }
    final fraction = changed / current.length;
    return MotionResult(motion: fraction > areaThreshold, changedFraction: fraction);
  }
}
