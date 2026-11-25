/// Thin abstraction over a numeric inference backend (ONNX Runtime or a fake).
/// Keeping this separate from [ObjectDetector] lets preprocessing/postprocessing
/// and model interpretation be tested without native libraries.
abstract class DetectorRuntime {
  Future<void> load();

  /// [input] is the flattened preprocessed tensor. Returns raw output tensors
  /// as a list of flat double lists.
  Future<List<List<double>>> run(List<double> input, List<int> shape);

  void dispose();
}

/// Deterministic fake used by tests: returns the canned tensors on every run.
/// Each element of [canned] is one flat output tensor.
class FakeDetectorRuntime implements DetectorRuntime {
  FakeDetectorRuntime({required this.canned});
  final List<List<double>> canned;
  List<int>? lastShape;

  @override
  Future<void> load() async {}

  @override
  Future<List<List<double>>> run(List<double> input, List<int> shape) async {
    lastShape = shape;
    return canned;
  }

  @override
  void dispose() {}
}
