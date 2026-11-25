import 'dart:typed_data';

import 'package:flutter_perception/src/detect/detector_runtime.dart';
import 'package:flutter_perception/src/detect/object_detector.dart';
import 'package:flutter_perception/src/frame.dart';
import 'package:flutter_test/flutter_test.dart';

Frame _dummy() => Frame(
    rgb: Uint8List(4 * 4 * 3),
    width: 4,
    height: 4,
    timestamp: Duration.zero,
    index: 0);

void main() {
  test('FakeDetectorRuntime records shape and returns canned output', () async {
    final rt = FakeDetectorRuntime(canned: [
      [1.0, 0.9, 0.1, 0.2, 0.5, 0.6]
    ]);
    await rt.load();
    final out = await rt.run([0, 0, 0], [1, 1, 3]);
    expect(out.first[1], 0.9);
    expect(rt.lastShape, [1, 1, 3]);
    rt.dispose();
  });

  test('NullDetector is unavailable and returns empty', () async {
    final d = NullDetector();
    expect(d.isAvailable, isFalse);
    expect(await d.detect(_dummy()), isEmpty);
  });

  test('FakeDetectorRuntime shape matches Task 5 preflight case', () async {
    final rt = FakeDetectorRuntime(canned: [
      [0.1, 0.2, 0.5, 0.6],
      [0.0],
      [0.95],
      [1.0]
    ]);
    await rt.load();
    await rt.run([0], [1, 8, 8, 3]);
    expect(rt.lastShape, [1, 8, 8, 3]);
    rt.dispose();
  });
}
