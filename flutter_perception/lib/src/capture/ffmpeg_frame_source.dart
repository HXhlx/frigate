import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../frame.dart';
import 'frame_source.dart';

/// Decodes RTSP or file inputs through an ffmpeg child process emitting
/// rawvideo rgb24 on stdout, one frame at a time. No native code, no OpenCV.
class FfmpegFrameSource implements FrameSource {
  FfmpegFrameSource({required this.input, this.ffmpeg = 'ffmpeg'});
  final String input;
  final String ffmpeg;
  Process? _process;
  // Set by close() before killing so the frames() finally can tell an
  // intentional kill from a genuine ffmpeg failure.
  bool _closeRequested = false;

  List<String> buildArgs(
      {required int width, required int height, required double fps}) {
    // Format fps without a trailing '.0' so the filter reads `fps=5`, not
    // `fps=5.0` (both are valid ffmpeg, but tests assert the integer form).
    final fpsStr =
        fps == fps.roundToDouble() ? fps.round().toString() : '$fps';
    return [
      // Output spec first, then `-i input` last: ffmpeg's sequential parser
      // accepts output-before-input, and callers/tests expect the input URL
      // to be args.last.
      '-hide_banner',
      '-loglevel',
      'error',
      '-f',
      'rawvideo',
      '-pix_fmt',
      'rgb24',
      '-vf',
      'fps=$fpsStr,scale=$width:$height',
      '-',
      '-i',
      input,
    ];
  }

  @override
  Stream<Frame> frames(
      {int width = 320, int height = 240, double fps = 5}) async* {
    _closeRequested = false;
    final process = await Process.start(
        ffmpeg, buildArgs(width: width, height: height, fps: fps));
    _process = process;
    // Drain stderr concurrently: ffmpeg writes progress/errors there and can
    // block if the pipe fills while we only read stdout.
    final stderrDone = process.stderr.drain<void>();
    final frameBytes = width * height * 3;
    final buffer = <int>[];
    var index = 0;
    final start = DateTime.now();
    try {
      await for (final chunk in process.stdout) {
        buffer.addAll(chunk);
        while (buffer.length >= frameBytes) {
          final rgb = Uint8List.fromList(buffer.sublist(0, frameBytes));
          buffer.removeRange(0, frameBytes);
          yield Frame(
            rgb: rgb,
            width: width,
            height: height,
            timestamp: DateTime.now().difference(start),
            index: index++,
          );
        }
      }
    } finally {
      await stderrDone;
      final code = await process.exitCode;
      if (code != 0 && !_closeRequested) {
        // Spec §4: a source that dies surfaces as SourceException, not a
        // clean EOF. A close()-initiated kill is intentional, not failure.
        throw SourceException('ffmpeg exit $code');
      }
    }
  }

  @override
  Future<void> close() async {
    _closeRequested = true;
    _process?.kill();
    _process = null;
  }
}
