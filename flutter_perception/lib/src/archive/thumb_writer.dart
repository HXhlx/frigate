import 'dart:io';

import 'package:image/image.dart' as img;

import '../detect/detection.dart';
import '../frame.dart';

/// Writes JPEG snapshots, optionally with green detection boxes overlaid
/// (mirrors the hx-ARB33P snapshot: has_snapshot with visible boxes).
class ThumbWriter {
  ThumbWriter({required this.dir});
  final String dir;

  Future<String> writeJpeg(Frame frame,
      {List<Detection> boxes = const []}) async {
    final image = img.Image(width: frame.width, height: frame.height);
    var i = 0;
    for (var y = 0; y < frame.height; y++) {
      for (var x = 0; x < frame.width; x++) {
        image.setPixelRgb(
            x, y, frame.rgb[i], frame.rgb[i + 1], frame.rgb[i + 2]);
        i += 3;
      }
    }
    for (final b in boxes) {
      final x0 = (b.xmin * frame.width).round().clamp(0, frame.width - 1);
      final y0 = (b.ymin * frame.height).round().clamp(0, frame.height - 1);
      final x1 = (b.xmax * frame.width).round().clamp(0, frame.width - 1);
      final y1 = (b.ymax * frame.height).round().clamp(0, frame.height - 1);
      img.drawRect(image,
          x1: x0, y1: y0, x2: x1, y2: y1,
          color: img.ColorRgb8(0, 255, 0), thickness: 2);
    }
    await Directory(dir).create(recursive: true);
    final path =
        '$dir/thumb_${frame.timestamp.inMilliseconds}_${frame.index}.jpg';
    final bytes = img.encodeJpg(image, quality: 80);
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }
}
