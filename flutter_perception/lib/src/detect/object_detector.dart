import '../frame.dart';
import 'detection.dart';

/// Runs object detection over a frame. Implementations must never throw for
/// "model missing": return an empty list and report [isAvailable] false.
abstract class ObjectDetector {
  bool get isAvailable;
  Future<List<Detection>> detect(Frame frame);
  Future<void> dispose();
}

/// Degraded detector used when no model/runtime is available. Motion gating
/// still produces events; only the object labels are empty.
class NullDetector implements ObjectDetector {
  @override
  bool get isAvailable => false;

  @override
  Future<List<Detection>> detect(Frame frame) async => const [];

  @override
  Future<void> dispose() async {}
}
