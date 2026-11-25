import 'package:flutter_perception/src/detect/detector_factory.dart';
import 'package:flutter_perception/src/detect/object_detector.dart';
import 'package:flutter_perception/src/detect/onnx_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('factory returns NullDetector when model path is null', () async {
    final detector = await buildDetector(resolveModelPath: () async => null);
    expect(detector, isA<NullDetector>());
    expect(detector.isAvailable, isFalse);
    await detector.dispose();
  });

  test('factory returns OnnxDetector when a model path resolves', () async {
    final detector =
        await buildDetector(resolveModelPath: () async => 'model.onnx');
    expect(detector, isA<OnnxDetector>());
    expect(detector.isAvailable, isTrue);
    await detector.dispose();
  });
}
