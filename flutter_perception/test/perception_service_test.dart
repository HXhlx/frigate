import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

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

/// Clock advancing 1s per read so the state machine's endTimeout fires
/// deterministically inside run(), without real sleeps.
class _FakeClock {
  DateTime _t = DateTime.utc(2026, 11, 26);
  DateTime call() {
    final t = _t;
    _t = _t.add(const Duration(seconds: 1));
    return t;
  }
}

/// Available detector that always reports one centered person box, so the
/// thumb should carry a green box.
class _BoxDetector implements ObjectDetector {
  @override
  bool get isAvailable => true;
  @override
  Future<List<Detection>> detect(Frame frame) async => const [
        Detection(label: 'person', score: 0.9,
            ymin: 0.4, xmin: 0.4, ymax: 0.6, xmax: 0.6),
      ];
  @override
  Future<void> dispose() async {}
}

double _meanBrightness(img.Image image) {
  var sum = 0.0;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final p = image.getPixel(x, y);
      sum += (p.r + p.g + p.b) / 3;
    }
  }
  return sum / (image.width * image.height);
}

bool _hasGreenBox(img.Image image) {
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final p = image.getPixel(x, y);
      if (p.r < 100 && p.g > 200 && p.b < 100) return true;
    }
  }
  return false;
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

  test('event thumb comes from the start frame with detection boxes',
      () async {
    final dir = await Directory.systemTemp.createTemp('ps_start');
    final store = ReviewStore.inMemory();
    final clock = _FakeClock();
    final sm = EventStateMachine(camera: 'front',
        endTimeout: const Duration(seconds: 5), now: clock.call);
    // black -> white (motion START, stashed) -> black (leave transition) ->
    // identical black stills until the timeout ends the event. The event
    // ends on a BLACK frame; only the stashed START frame is white.
    final frames = <Frame>[
      _frame(0),
      _frame(1, bright: true),
      _frame(2),
      _frame(3),
      _frame(4),
      _frame(5),
      _frame(6),
      _frame(7),
    ];
    final service = PerceptionService(
      source: _ScriptedSource(frames),
      detector: _BoxDetector(),
      store: store,
      thumbWriter: ThumbWriter(dir: dir.path),
      camera: 'front',
      gate: MotionGate(downscale: 1, areaThreshold: 0.001),
      stateMachine: sm,
    );
    await service.run();
    final saved = store.recent().single;
    expect(saved.objects, contains('person'));
    expect(saved.thumbPath, isNotNull);
    final thumb = img.decodeJpg(File(saved.thumbPath!).readAsBytesSync());
    expect(thumb, isNotNull);
    expect(thumb!.width, 24);
    expect(_meanBrightness(thumb), greaterThan(200));
    expect(_hasGreenBox(thumb), isTrue);
    await dir.delete(recursive: true);
    store.close();
  });

  test('close mid-event writes the stashed start frame as the thumb',
      () async {
    final dir = await Directory.systemTemp.createTemp('ps_close');
    final store = ReviewStore.inMemory();
    final sink = _RecordingSink();
    final frames = <Frame>[_frame(0), _frame(1, bright: true)];
    final service = PerceptionService(
      source: _ScriptedSource(frames),
      detector: NullDetector(),
      store: store,
      thumbWriter: ThumbWriter(dir: dir.path),
      camera: 'front',
      sink: sink,
      gate: MotionGate(downscale: 1, areaThreshold: 0.001),
    );
    await service.run(); // stream ends with the event still active
    await service.close(); // forceEnd flush
    final saved = store.recent().single;
    expect(saved.endTime, isNotNull);
    expect(saved.thumbPath, isNotNull);
    final thumb = img.decodeJpg(File(saved.thumbPath!).readAsBytesSync());
    expect(thumb, isNotNull);
    expect(thumb!.width, 24); // real start frame, not a 1x1 placeholder
    expect(thumb.height, 24);
    expect(_meanBrightness(thumb), greaterThan(200));
    await dir.delete(recursive: true);
    store.close();
  });

  test('close with no stashed start frame saves the event without a thumb',
      () async {
    final dir = await Directory.systemTemp.createTemp('ps_nothumb');
    final store = ReviewStore.inMemory();
    // Prime the machine outside the service so the service never stashed
    // a start frame for the active event.
    final sm = EventStateMachine(camera: 'front');
    sm.step(
        frame: _frame(9, bright: true),
        motion: const MotionResult(motion: true, changedFraction: 0.5),
        tracked: const []);
    final service = PerceptionService(
      source: _ScriptedSource([_frame(0)]),
      detector: NullDetector(),
      store: store,
      thumbWriter: ThumbWriter(dir: dir.path),
      camera: 'front',
      gate: MotionGate(downscale: 1, areaThreshold: 0.001),
      stateMachine: sm,
    );
    await service.run();
    await service.close();
    final saved = store.recent().single;
    expect(saved.endTime, isNotNull);
    expect(saved.thumbPath, isNull);
    expect(await dir.list().toList(), isEmpty); // no placeholder jpg
    await dir.delete(recursive: true);
    store.close();
  });
}
