import 'package:flutter_perception/src/capture/ffmpeg_frame_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('buildArgs targets rawvideo rgb24 at requested size and fps', () {
    final src = FfmpegFrameSource(input: 'rtsp://cam/stream');
    final args = src.buildArgs(width: 320, height: 240, fps: 5);
    expect(args, contains('rawvideo'));
    expect(args, contains('rgb24'));
    expect(args.join(' '), contains('320:240'));
    expect(args.join(' '), contains('fps=5'));
    expect(args.last, 'rtsp://cam/stream');
  });
}
