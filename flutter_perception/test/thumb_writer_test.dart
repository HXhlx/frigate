import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_perception/src/archive/thumb_writer.dart';
import 'package:flutter_perception/src/detect/detection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('writes a non-empty jpeg file', () async {
    final dir = await Directory.systemTemp.createTemp('thumb_test');
    final writer = ThumbWriter(dir: dir.path);
    final frame = Frame(
        rgb: Uint8List(32 * 32 * 3)..fillRange(0, 32 * 32 * 3, 120),
        width: 32,
        height: 32,
        timestamp: Duration.zero,
        index: 0);
    final path = await writer.writeJpeg(frame, boxes: const [
      Detection(label: 'person', score: 0.9,
          ymin: 0.1, xmin: 0.1, ymax: 0.5, xmax: 0.5),
    ]);
    final file = File(path);
    expect(file.existsSync(), isTrue);
    expect(await file.length(), greaterThan(0));
    await dir.delete(recursive: true);
  });
}
