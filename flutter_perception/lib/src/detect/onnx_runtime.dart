import 'dart:io';
import 'dart:typed_data';

import 'package:onnxruntime/onnxruntime.dart';

import 'detector_runtime.dart';

/// Adapter over the real `onnxruntime` plugin (FFI). Creates one session at
/// [load]. The input tensor name and output order are read from the session
/// itself (`inputNames`/`outputNames`), never hardcoded: [run] returns outputs
/// in the fixed flat SSD order that `OnnxDetector.postProcessSsd` consumes
/// (boxes, classes, scores, count), whatever the model's raw output order.
class OnnxRuntimeAdapter implements DetectorRuntime {
  OnnxRuntimeAdapter(this.modelPath, {this.uint8Input = true});

  final String modelPath;

  /// The ONNX-zoo SSD MobileNet declares a uint8 `image_tensor:0` input, so
  /// the normalized 0..1 doubles from the detector are rescaled to 0..255
  /// bytes. Float-input models set this to false and get a float32 tensor.
  // ponytail: per-model flag instead of probing session input dtypes (the
  // plugin does not expose them); read real type info if more models land.
  final bool uint8Input;
  OrtSession? _session;
  OrtRunOptions? _runOptions;
  String? _inputName;

  @override
  Future<void> load() async {
    if (_session != null) return;
    final options = OrtSessionOptions();
    // fromBuffer, not fromFile: fromFile passes the path through FFI as UTF-8
    // and this ORT DLL's CreateSession fails to open it on zh-CN Windows
    // (narrow ANSI path); reading the bytes in Dart sidesteps the boundary.
    _session = OrtSession.fromBuffer(File(modelPath).readAsBytesSync(), options);
    options.release(); // CreateSession copies the options.
    _inputName = _session!.inputNames.first;
    _runOptions = OrtRunOptions();
  }

  @override
  Future<List<List<double>>> run(List<double> input, List<int> shape) async {
    final session = _session;
    final inputName = _inputName;
    final runOptions = _runOptions;
    if (session == null || inputName == null || runOptions == null) {
      throw StateError('session not loaded');
    }
    final tensor = uint8Input
        ? OrtValueTensor.createTensorWithDataList(
            Uint8List.fromList(input.map((v) {
              final b = (v * 255).round();
              return b < 0 ? 0 : (b > 255 ? 255 : b);
            }).toList()),
            shape)
        : OrtValueTensor.createTensorWithDataList(
            Float32List.fromList(input), shape);
    // Default outputNames = session.outputNames, so outputs[i] matches it.
    final outputs = session.run(runOptions, {inputName: tensor});
    tensor.release();
    final byName = <String, List<double>>{};
    for (var i = 0; i < outputs.length; i++) {
      final o = outputs[i];
      if (o == null) continue;
      final value = o.value;
      if (value is List) {
        byName[session.outputNames[i]] = _flatten(value);
      }
      o.release();
    }
    return orderSsdOutputs(byName);
  }

  /// Reorders named outputs into the flat SSD order postProcessSsd expects:
  /// boxes, classes, scores, count (count is read but unused downstream).
  /// Names are matched by keyword (box/class/score/num|count); when the model
  /// uses names nothing matches, the raw model order is kept.
  // ponytail: name-keyword heuristic; switch to shape-based mapping if a
  // future model names outputs opaquely (output_0...) or orders them oddly.
  static List<List<double>> orderSsdOutputs(Map<String, List<double>> byName) {
    List<double>? boxes, classes, scores, count;
    for (final e in byName.entries) {
      final n = e.key.toLowerCase();
      if (n.contains('box')) {
        boxes ??= e.value;
      } else if (n.contains('class')) {
        classes ??= e.value;
      } else if (n.contains('score')) {
        scores ??= e.value;
      } else if (n.contains('num') || n.contains('count')) {
        count ??= e.value;
      }
    }
    if (boxes == null || classes == null || scores == null || count == null) {
      return byName.values.toList();
    }
    return [boxes, classes, scores, count];
  }

  List<double> _flatten(List<dynamic> nested) {
    final out = <double>[];
    void walk(dynamic v) {
      if (v is List) {
        for (final e in v) {
          walk(e);
        }
      } else if (v is num) {
        out.add(v.toDouble());
      }
    }

    walk(nested);
    return out;
  }

  @override
  void dispose() {
    _runOptions?.release();
    _runOptions = null;
    _session?.release();
    _session = null;
  }
}
