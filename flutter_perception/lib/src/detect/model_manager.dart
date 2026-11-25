import 'dart:io';

/// Downloads and caches the detection model. The HTTP getter is injected so
/// tests never touch the network and production can pass a real client.
class ModelManager {
  ModelManager({
    required this.cacheDir,
    required this.httpGet,
    Uri? modelUrl,
  }) : modelUrl = modelUrl ?? defaultModelUrl;

  final String cacheDir;
  final Future<List<int>> Function(Uri) httpGet;
  final Uri modelUrl;

  /// ONNX model zoo SSD MobileNet v1 (COCO). Verified reachable 2026-11-25.
  /// github.com/raw/ redirects to media.githubusercontent.com and serves the
  /// real 29 MB file; raw.githubusercontent.com serves its 133-byte git-lfs
  /// pointer, which is not a loadable model.
  static final Uri defaultModelUrl = Uri.parse(
    'https://github.com/onnx/models/raw/main/validated/vision/'
    'object_detection_segmentation/ssd-mobilenetv1/model/'
    'ssd_mobilenet_v1_10.onnx',
  );

  String get _path {
    final name = modelUrl.pathSegments.isEmpty
        ? 'model.onnx'
        : modelUrl.pathSegments.last;
    return '$cacheDir/$name';
  }

  /// Returns the local model path, downloading it when absent. Returns null on
  /// any failure (offline, disk) so callers degrade instead of crashing.
  Future<String?> ensureModel() async {
    final file = File(_path);
    if (file.existsSync() && await file.length() > 0) return file.path;
    try {
      final bytes = await httpGet(modelUrl);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
