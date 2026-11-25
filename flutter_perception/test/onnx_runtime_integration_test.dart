@Tags(['integration'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/src/detect/detector_factory.dart';
import 'package:flutter_perception/src/detect/model_manager.dart';
import 'package:flutter_perception/src/frame.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Requires the real onnxruntime.dll reachable via PATH (the plugin loads it
  // with DynamicLibrary.open) whenever a model is present.
  test('real detector loads and runs on a synthetic frame', () async {
    final manager = ModelManager(
      cacheDir: '${Directory.systemTemp.path}/fl_perception_models_it',
      httpGet: (uri) async => <int>[],
      modelUrl: Uri.parse('file:///nonexistent'),
    );
    final local = File('${manager.cacheDir}/model.onnx');
    if (!local.existsSync()) {
      markTestSkipped('model not present at ${local.path}');
      return;
    }
    final detector =
        await buildDetector(resolveModelPath: () async => local.path);
    expect(detector.isAvailable, isTrue);
    final frame = Frame(
        rgb: Uint8List(320 * 320 * 3), width: 320, height: 320,
        timestamp: Duration.zero, index: 0);
    expect(await detector.detect(frame), isA<List>());
    await detector.dispose();
  });
}
