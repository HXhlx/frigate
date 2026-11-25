// A CLI probe: printing to stdout is its output contract.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/src/detect/detector_factory.dart';
import 'package:flutter_perception/src/detect/model_manager.dart';
import 'package:flutter_perception/src/frame.dart';
import 'package:image/image.dart' as img;

/// CLI probe: runs the real ONNX detector over one image frame and prints
/// the detections. Exit codes: 0 inference ran, 1 image undecodable,
/// 2 detector unavailable (degraded mode, e.g. model download blocked).
///
/// The `onnxruntime` plugin imports `package:flutter/services.dart`
/// (transitively `dart:ui`), so this entry point cannot run on the plain
/// `dart` VM — run it under a Flutter-tester host instead:
///   flutter test tool/onnx_probe.dart --timeout 600s
/// with the plugin's windows/ directory on PATH (for onnxruntime.dll).
Future<void> main([List<String>? args]) async {
  final code = await runProbe(args ?? const []);
  if (Platform.environment['FLUTTER_TEST'] == 'true') {
    // Under `flutter test tool/onnx_probe.dart` exit() would kill the test
    // host before the prints above are flushed; print the code instead.
    print('probe exit code: $code');
    return;
  }
  exit(code);
}

Future<int> runProbe(List<String> args) async {
  final imagePath = args.isNotEmpty ? args.first : 'sample.jpg';
  final manager = ModelManager(
    cacheDir: '${Directory.systemTemp.path}/fl_perception_models',
    httpGet: (uri) async {
      final client = HttpClient();
      final req = await client.getUrl(uri);
      final res = await req.close();
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
      }
      client.close();
      return bytes;
    },
  );
  final detector = await buildDetector(resolveModelPath: manager.ensureModel);
  if (!detector.isAvailable) {
    stderr.writeln('detector unavailable: degraded mode (no model/runtime)');
    await detector.dispose();
    return 2;
  }
  final decoded = img.decodeImage(File(imagePath).readAsBytesSync());
  if (decoded == null) {
    stderr.writeln('cannot decode $imagePath');
    await detector.dispose();
    return 1;
  }
  final rgb = Uint8List(decoded.width * decoded.height * 3);
  var i = 0;
  for (var y = 0; y < decoded.height; y++) {
    for (var x = 0; x < decoded.width; x++) {
      final p = decoded.getPixel(x, y);
      rgb[i++] = p.r.toInt();
      rgb[i++] = p.g.toInt();
      rgb[i++] = p.b.toInt();
    }
  }
  final frame = Frame(rgb: rgb, width: decoded.width, height: decoded.height,
      timestamp: Duration.zero, index: 0);
  final dets = await detector.detect(frame);
  print('detections: ${dets.length}');
  for (final d in dets) {
    print('  ${d.label} ${d.score.toStringAsFixed(3)}');
  }
  await detector.dispose();
  return 0;
}
