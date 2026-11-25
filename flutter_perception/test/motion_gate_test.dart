import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';

Frame _solid(int w, int h, int value, {int index = 0}) {
  final bytes = Uint8List(w * h * 3)..fillRange(0, w * h * 3, value);
  return Frame(rgb: bytes, width: w, height: h,
      timestamp: Duration.zero, index: index);
}

void main() {
  test('identical frames report no motion', () {
    final gate = MotionGate();
    gate.evaluate(_solid(40, 40, 10, index: 0));
    final r = gate.evaluate(_solid(40, 40, 10, index: 1));
    expect(r.motion, isFalse);
    expect(r.changedFraction, lessThan(0.01));
  });

  test('large moving block reports motion', () {
    final gate = MotionGate();
    gate.evaluate(_solid(40, 40, 10, index: 0));
    final moved = _solid(40, 40, 10, index: 1);
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final o = (y * 40 + x) * 3;
        moved.rgb[o] = 255;
        moved.rgb[o + 1] = 255;
        moved.rgb[o + 2] = 255;
      }
    }
    final r = gate.evaluate(moved);
    expect(r.motion, isTrue);
    expect(r.changedFraction, greaterThan(0.05));
  });
}
