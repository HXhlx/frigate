import 'dart:typed_data';

import 'package:flutter_perception/src/capture/android_camera_frame_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('yuv420 to rgb produces w*h*3 bytes with gray luma preserved', () {
    const w = 4, h = 4;
    final y = Uint8List(w * h)..fillRange(0, w * h, 128);
    final u = Uint8List((w * h) ~/ 4)..fillRange(0, (w * h) ~/ 4, 128);
    final v = Uint8List((w * h) ~/ 4)..fillRange(0, (w * h) ~/ 4, 128);
    final rgb = AndroidCameraFrameSource.yuv420ToRgb(
        y: y, u: u, v: v, width: w, height: h);
    expect(rgb.length, w * h * 3);
    expect(rgb[0], closeTo(128, 8));
  });
}
