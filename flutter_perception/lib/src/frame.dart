import 'dart:typed_data';

/// One decoded video frame. `rgb` is tightly packed w*h*3 bytes.
class Frame {
  const Frame({
    required this.rgb,
    required this.width,
    required this.height,
    required this.timestamp,
    required this.index,
  }) : assert(rgb.length >= width * height * 3);

  final Uint8List rgb;
  final int width;
  final int height;
  final Duration timestamp;
  final int index;
}
