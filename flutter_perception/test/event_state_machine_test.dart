import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';

Frame _f(int i) => Frame(
    rgb: Uint8List(16 * 16 * 3),
    width: 16,
    height: 16,
    timestamp: Duration(milliseconds: i * 100),
    index: i);
const _motion = MotionResult(motion: true, changedFraction: 0.2);
const _still = MotionResult(motion: false, changedFraction: 0.0);

/// Mutable fake clock advanced manually between [EventStateMachine.step]
/// calls so the endTimeout is deterministic.
class _FakeClock {
  DateTime _t = DateTime.utc(2026, 11, 25);
  DateTime call() => _t;
  void advance(Duration d) => _t = _t.add(d);
}

void main() {
  test('motion starts an event and timeout ends it', () {
    final clock = _FakeClock();
    final sm = EventStateMachine(
        camera: 'front',
        endTimeout: const Duration(milliseconds: 300),
        now: clock.call);
    expect(sm.step(frame: _f(0), motion: _motion, tracked: const []), isNull);
    clock.advance(const Duration(milliseconds: 100));
    expect(sm.step(frame: _f(1), motion: _still, tracked: const []), isNull);
    clock.advance(const Duration(seconds: 10));
    final done = sm.step(frame: _f(10), motion: _still, tracked: const []);
    expect(done, isNotNull);
    expect(done!.camera, 'front');
    expect(done.endTime, isNotNull);
  });

  test('no event when only still frames', () {
    final sm = EventStateMachine(camera: 'c');
    expect(sm.step(frame: _f(0), motion: _still, tracked: const []), isNull);
    expect(sm.step(frame: _f(1), motion: _still, tracked: const []), isNull);
  });

  test('forceEnd flushes an active event', () {
    final sm = EventStateMachine(camera: 'c');
    sm.step(frame: _f(0), motion: _motion, tracked: const []);
    final e = sm.forceEnd();
    expect(e, isNotNull);
    expect(sm.forceEnd(), isNull);
  });
}
