import 'dart:typed_data';

import 'package:flutter_perception/src/detect/detector_runtime.dart';
import 'package:flutter_perception/src/detect/onnx_detector.dart';
import 'package:flutter_perception/src/frame.dart';
import 'package:flutter_test/flutter_test.dart';

Frame _frame(int w, int h) => Frame(
    rgb: Uint8List(w * h * 3),
    width: w,
    height: h,
    timestamp: Duration.zero,
    index: 0);

void main() {
  test('postProcessSsd keeps scores above threshold and maps labels', () {
    // Flattened SSD boxes tensor: two rows of ymin,xmin,ymax,xmax.
    final boxes = [
      0.1, 0.2, 0.5, 0.6, //
      0.0, 0.0, 0.1, 0.1,
    ];
    final classes = [0.0, 2.0];
    final scores = [0.9, 0.1];
    final count = [2.0];
    final det = OnnxDetector.postProcessSsd([boxes, classes, scores, count],
        scoreThreshold: 0.4);
    expect(det.length, 1);
    expect(det.first.label, 'person');
    expect(det.first.score, closeTo(0.9, 1e-6));
  });

  test('detect runs runtime with NHWC shape and returns detections', () async {
    final rt = FakeDetectorRuntime(canned: [
      [0.1, 0.2, 0.5, 0.6],
      [0.0],
      [0.95],
      [1.0],
    ]);
    final det = OnnxDetector(runtime: rt, inputWidth: 8, inputHeight: 8);
    expect(det.isAvailable, true);
    final out = await det.detect(_frame(8, 8));
    expect(rt.lastShape, [1, 8, 8, 3]);
    expect(out.single.label, 'person');
  });
}
