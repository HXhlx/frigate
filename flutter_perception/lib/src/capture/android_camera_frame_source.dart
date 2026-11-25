import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';

import '../frame.dart';
import 'frame_source.dart';

/// Android camera frame source over the `camera` plugin's image stream.
/// Kept thin so the plugin is the only Android dependency.
class AndroidCameraFrameSource implements FrameSource {
  AndroidCameraFrameSource({required this.cameraDescription});
  final CameraDescription cameraDescription;
  CameraController? _controller;
  // Held as a field so close() can end the frame stream: without closing it,
  // a consumer suspended in `await for` over frames() hangs forever after
  // close() stopped the camera.
  StreamController<CameraImage>? _input;
  bool _streamActive = false;

  @override
  Stream<Frame> frames(
      {int width = 320, int height = 240, double fps = 5}) async* {
    final controller = CameraController(
      cameraDescription,
      ResolutionPreset.low,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    _controller = controller;
    await controller.initialize();
    final input = StreamController<CameraImage>();
    _input = input;
    await controller.startImageStream(input.add);
    _streamActive = true;
    var index = 0;
    final start = DateTime.now();
    try {
      await for (final image in input.stream) {
        final rgb = yuv420ToRgb(
          y: image.planes[0].bytes,
          u: image.planes[1].bytes,
          v: image.planes[2].bytes,
          width: image.width,
          height: image.height,
          rowStride: image.planes[0].bytesPerRow,
          pixelStride: image.planes[0].bytesPerPixel ?? 1,
          uvRowStride: image.planes[1].bytesPerRow,
          uvPixelStride: image.planes[1].bytesPerPixel ?? 1,
        );
        yield Frame(rgb: rgb, width: image.width, height: image.height,
            timestamp: DateTime.now().difference(start), index: index++);
      }
    } finally {
      await _stopImageStream(controller);
      // close() may already have closed (and nulled) the controller; the
      // null check keeps this finally idempotent.
      final pending = _input;
      _input = null;
      if (pending != null) await pending.close();
    }
  }

  /// Idempotent: safe to call from both the frames() finally and close().
  Future<void> _stopImageStream(CameraController controller) async {
    if (!_streamActive) return;
    _streamActive = false;
    try {
      await controller.stopImageStream();
    } catch (_) {
      // Stream may already be stopped; nothing to do.
    }
  }

  /// BT.601 YUV420 to RGB. Stride-aware: camera planes are padded.
  static Uint8List yuv420ToRgb({
    required Uint8List y,
    required Uint8List u,
    required Uint8List v,
    required int width,
    required int height,
    int rowStride = 0,
    int pixelStride = 1,
    int uvRowStride = 0,
    int uvPixelStride = 0,
  }) {
    final stride = rowStride == 0 ? width : rowStride;
    final uvStride = uvRowStride == 0 ? stride ~/ 2 : uvRowStride;
    final uvPStride = uvPixelStride == 0 ? pixelStride : uvPixelStride;
    final out = Uint8List(width * height * 3);
    var o = 0;
    for (var j = 0; j < height; j++) {
      for (var i = 0; i < width; i++) {
        final yIndex = j * stride + i * pixelStride;
        final uvIndex = (j ~/ 2) * uvStride + (i ~/ 2) * uvPStride;
        final yv = y[yIndex < y.length ? yIndex : y.length - 1];
        final uv = u[uvIndex < u.length ? uvIndex : u.length - 1] - 128;
        final vv = v[uvIndex < v.length ? uvIndex : v.length - 1] - 128;
        final r = yv + 1.402 * vv;
        final g = yv - 0.344136 * uv - 0.714136 * vv;
        final b = yv + 1.772 * uv;
        out[o++] = r.clamp(0, 255).toInt();
        out[o++] = g.clamp(0, 255).toInt();
        out[o++] = b.clamp(0, 255).toInt();
      }
    }
    return out;
  }

  @override
  Future<void> close() async {
    // Close the frame stream first: it delivers the done event that unblocks
    // a consumer suspended in `await for` over frames().
    final input = _input;
    _input = null;
    if (input != null) await input.close();
    final controller = _controller;
    if (controller == null) return;
    await _stopImageStream(controller);
    await controller.dispose();
  }
}
