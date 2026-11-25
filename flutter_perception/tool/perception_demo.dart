// A CLI demo: printing to stdout is its output contract.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:flutter_perception/src/archive/review_store.dart';
import 'package:flutter_perception/src/archive/thumb_writer.dart';
import 'package:flutter_perception/src/capture/ffmpeg_frame_source.dart';
import 'package:flutter_perception/src/detect/detector_factory.dart';
import 'package:flutter_perception/src/detect/model_manager.dart';
import 'package:flutter_perception/src/motion/motion_gate.dart';
import 'package:flutter_perception/src/perception_service.dart';
import 'package:flutter_perception/src/sink.dart';

class _PrintSink implements OmiEventSink {
  @override
  void emit(event) => stdout.writeln(
      'EVENT ${event.id} objects=${event.objects} thumb=${event.thumbPath}');
}

Future<String?> _download() async {
  final manager = ModelManager(
    cacheDir: '${Directory.systemTemp.path}/fl_perception_models',
    httpGet: (u) async {
      final client = HttpClient();
      final res = await (await client.getUrl(u)).close();
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
      }
      client.close();
      return bytes;
    },
  );
  return manager.ensureModel();
}

/// File-playback demo: ffmpeg decode -> motion gate -> (optional real ONNX
/// detection) -> review events -> SQLite archive + JPEG thumbs.
///
/// The `onnxruntime` plugin imports `dart:ui`, so like `tool/onnx_probe.dart`
/// this cannot run under plain `dart run` — run it under a Flutter-tester
/// host instead (which also can't forward CLI args, hence the env fallbacks):
///   PERCEPTION_INPUT=`mp4 path` PERCEPTION_OUT=`out dir` \
///     flutter test tool/perception_demo.dart --timeout 600s
/// `dart run tool/perception_demo.dart <mp4> <outDir>` keeps working wherever
/// the plugin does load.
Future<void> main([List<String>? args]) async {
  final a = args ?? const <String>[];
  final input = a.isNotEmpty
      ? a.first
      : Platform.environment['PERCEPTION_INPUT'] ??
          'debug/person-bicycle-car-detection.mp4';
  final outDir = a.length > 1
      ? a[1]
      : Platform.environment['PERCEPTION_OUT'] ?? 'out_perception';
  // sqlite3 cannot open review.db before the directory exists.
  await Directory(outDir).create(recursive: true);
  final store = ReviewStore.open('$outDir/review.db');
  final detector = await buildDetector(resolveModelPath: _download);
  final service = PerceptionService(
    source: FfmpegFrameSource(input: input),
    detector: detector,
    store: store,
    thumbWriter: ThumbWriter(dir: '$outDir/thumbs'),
    camera: 'demo',
    sink: _PrintSink(),
    gate: MotionGate(),
  );
  stdout.writeln(
      'running perception on $input (detector available=${detector.isAvailable})');
  await service.run(maxFrames: 300);
  await service.close();
  final count = store.recent(limit: 1000).length;
  store.close();
  stdout.writeln('done, events: $count');
}
