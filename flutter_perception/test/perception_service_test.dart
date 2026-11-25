import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';

class _ScriptedSource implements FrameSource {
  _ScriptedSource(this._frames);
  final List<Frame> _frames;
  @override
  Stream<Frame> frames(
          {int width = 320, int height = 240, double fps = 5}) =>
      Stream.fromIterable(_frames);
  @override
  Future<void> close() async {}
}

Frame _frame(int i, {bool bright = false}) {
  final rgb = Uint8List(24 * 24 * 3);
  if (bright) {
    for (var k = 0; k < rgb.length; k++) {
      rgb[k] = 255;
    }
  }
  return Frame(rgb: rgb, width: 24, height: 24,
      timestamp: Duration(milliseconds: i * 100), index: i);
}

class _RecordingSink implements OmiEventSink {
  final events = <ReviewEvent>[];
  @override
  void emit(ReviewEvent event) => events.add(event);
}

void main() {
  test('motion burst produces saved and emitted events', () async {
    final dir = await Directory.systemTemp.createTemp('ps_test');
    final store = ReviewStore.inMemory();
    final sink = _RecordingSink();
    final frames = <Frame>[
      _frame(0),
      _frame(1, bright: true),
      _frame(2),
      _frame(3, bright: true),
      _frame(4),
    ];
    final service = PerceptionService(
      source: _ScriptedSource(frames),
      detector: NullDetector(),
      store: store,
      thumbWriter: ThumbWriter(dir: dir.path),
      camera: 'front',
      sink: sink,
      gate: MotionGate(downscale: 1, areaThreshold: 0.001),
    );
    await service.run();
    await service.close();
    expect(sink.events.length, greaterThanOrEqualTo(1));
    expect(store.recent().length, greaterThanOrEqualTo(1));
    await dir.delete(recursive: true);
    store.close();
  });
}
