import 'object_detector.dart';

/// Builds an ObjectDetector. When no model path resolves (offline, missing
/// runtime), returns NullDetector so capture keeps running degraded.
Future<ObjectDetector> buildDetector({
  Future<String?> Function()? resolveModelPath,
}) async {
  final path = resolveModelPath == null ? null : await resolveModelPath();
  if (path == null || path.isEmpty) return NullDetector();
  return NullDetector(); // real ONNX wiring added in Task 15
}
