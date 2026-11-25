import '../frame.dart';
import 'detection.dart';
import 'detector_runtime.dart';
import 'object_detector.dart';

/// SSD-style ONNX detector (ssd_mobilenet / ssdlite family). Preprocesses to a
/// square NHWC float tensor normalized to 0..1 and decodes the standard SSD
/// 4-output signature. Model-agnostic to the runtime behind [DetectorRuntime].
class OnnxDetector implements ObjectDetector {
  OnnxDetector({
    required DetectorRuntime runtime,
    this.inputWidth = 300,
    this.inputHeight = 300,
    this.scoreThreshold = 0.4,
    LabelMap? labels,
  })  : _runtime = runtime,
        _labels = labels ?? LabelMap(kCocoLabels);

  final DetectorRuntime _runtime;
  final LabelMap _labels;
  final int inputWidth;
  final int inputHeight;
  final double scoreThreshold;
  bool _loaded = false;

  /// A constructed OnnxDetector means a model path resolved and a runtime was
  /// supplied, so detection is considered available; the lazy `load()` runs on
  /// the first [detect] and a load failure surfaces as a caught degrade there.
  @override
  bool get isAvailable => true;

  /// Resize (nearest) + normalize to 0..1 NHWC RGB.
  List<double> preprocess(Frame frame) {
    final out = List<double>.filled(inputWidth * inputHeight * 3, 0);
    var o = 0;
    for (var y = 0; y < inputHeight; y++) {
      final sy = (y * frame.height / inputHeight).floor();
      for (var x = 0; x < inputWidth; x++) {
        final sx = (x * frame.width / inputWidth).floor();
        final s = (sy * frame.width + sx) * 3;
        out[o++] = frame.rgb[s] / 255.0;
        out[o++] = frame.rgb[s + 1] / 255.0;
        out[o++] = frame.rgb[s + 2] / 255.0;
      }
    }
    return out;
  }

  @override
  Future<List<Detection>> detect(Frame frame) async {
    if (!_loaded) {
      await _runtime.load();
      _loaded = true;
    }
    final input = preprocess(frame);
    final outputs = await _runtime.run(input, [1, inputHeight, inputWidth, 3]);
    if (outputs.length < 4) return const [];
    return postProcessSsd(outputs,
        scoreThreshold: scoreThreshold, labels: _labels);
  }

  /// Standard SSD outputs: boxes(num,4 = ymin,xmin,ymax,xmax), classes(num),
  /// scores(num), count(1). Ignores the count tensor and filters by score.
  static List<Detection> postProcessSsd(
    List<List<double>> outputs, {
    double scoreThreshold = 0.4,
    LabelMap? labels,
  }) {
    final map = labels ?? LabelMap(kCocoLabels);
    final boxes = outputs[0];
    final classes = outputs[1];
    final scores = outputs[2];
    final n = scores.length;
    final dets = <Detection>[];
    for (var i = 0; i < n; i++) {
      final score = scores[i];
      if (score < scoreThreshold) continue;
      final label = map.labelFor(classes[i].round());
      if (label == null) continue;
      final b = i * 4;
      if (b + 3 >= boxes.length) break;
      dets.add(Detection(
        label: label,
        score: score,
        ymin: boxes[b],
        xmin: boxes[b + 1],
        ymax: boxes[b + 2],
        xmax: boxes[b + 3],
      ));
    }
    return dets;
  }

  @override
  Future<void> dispose() async => _runtime.dispose();
}
