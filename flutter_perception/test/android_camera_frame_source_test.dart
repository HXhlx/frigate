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

  test('yuv420 to rgb honors separate chroma row stride', () {
    const w = 4, h = 4;
    const uvRowStride = 6; // chroma rows padded independently of luma
    final y = Uint8List(w * h)..fillRange(0, w * h, 128);
    // two chroma rows: row 0 neutral, row 1 saturated; row 1 starts at
    // offset uvRowStride, NOT stride ~/ 2 (= 2).
    final u = Uint8List(2 * uvRowStride)
      ..fillRange(0, uvRowStride, 128)
      ..fillRange(uvRowStride, 2 * uvRowStride, 200);
    final v = Uint8List(2 * uvRowStride)
      ..fillRange(0, uvRowStride, 128)
      ..fillRange(uvRowStride, 2 * uvRowStride, 200);
    final rgb = AndroidCameraFrameSource.yuv420ToRgb(
        y: y, u: u, v: v, width: w, height: h, uvRowStride: uvRowStride);
    // pixel row 2 reads chroma row 1: u=v=200 gives R ~ 229, G ~ 52.
    expect(rgb[2 * w * 3], closeTo(229, 8));
    expect(rgb[2 * w * 3 + 1], closeTo(52, 8));
  });
}
