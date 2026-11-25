import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Frame holds dimensions and bytes', () {
    final frame = Frame(
      rgb: Uint8List(2 * 2 * 3),
      width: 2,
      height: 2,
      timestamp: Duration.zero,
      index: 0,
    );
    expect(frame.width, 2);
    expect(frame.rgb.length, 12);
  });
}
