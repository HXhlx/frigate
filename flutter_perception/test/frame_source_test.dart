import 'dart:io';

import 'package:flutter_perception/src/capture/ffmpeg_frame_source.dart';
import 'package:flutter_perception/src/capture/frame_source.dart';
import 'package:flutter_test/flutter_test.dart';

bool get _ffmpegAvailable {
  try {
    return Process.runSync('ffmpeg', ['-version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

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

  test('non-zero ffmpeg exit surfaces as SourceException, not clean EOF',
      () async {
    if (!_ffmpegAvailable) {
      markTestSkipped('ffmpeg not on PATH');
      return;
    }
    final src = FfmpegFrameSource(input: 'no_such_input_file.mp4');
    try {
      await expectLater(
          src.frames().drain<void>(),
          throwsA(isA<SourceException>().having(
              (e) => e.message, 'message', contains('ffmpeg exit'))));
    } finally {
      await src.close();
    }
  });

  test('close() mid-stream ends frames without throwing', () async {
    if (!_ffmpegAvailable) {
      markTestSkipped('ffmpeg not on PATH');
      return;
    }
    final tmp = await Directory.systemTemp.createTemp('ffsrc_close');
    final clip = '${tmp.path}/clip.mp4';
    final gen = Process.runSync('ffmpeg', [
      '-y',
      '-f', 'lavfi',
      '-i', 'testsrc=duration=4:size=320x240:rate=10',
      '-pix_fmt', 'yuv420p',
      clip,
    ]);
    expect(gen.exitCode, 0);
    final src = FfmpegFrameSource(input: clip);
    var frames = 0;
    try {
      await for (final _ in src.frames()) {
        frames++;
        if (frames == 1) await src.close(); // kill the child process
      }
    } finally {
      await src.close();
    }
    expect(frames, greaterThanOrEqualTo(1));
    await tmp.delete(recursive: true);
  });
}
