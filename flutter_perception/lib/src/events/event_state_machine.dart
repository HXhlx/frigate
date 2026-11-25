import '../frame.dart';
import '../motion/motion_gate.dart';
import '../track/centroid_tracker.dart';
import 'review_event.dart';

/// Turns per-frame motion + tracked objects into Frigate-shaped review events.
/// An event starts on the first motion frame, accumulates object labels, and
/// completes after [endTimeout] of continuous stillness. The clock is injected
/// so tests are deterministic.
class EventStateMachine {
  EventStateMachine({
    required this.camera,
    this.endTimeout = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final String camera;
  final Duration endTimeout;
  final DateTime Function() _now;

  /// True while an event is open. Lets the caller stash the start frame
  /// before [step] opens the event (the SM itself only reports completions).
  bool get hasActiveEvent => _active;

  bool _active = false;
  DateTime? _start;
  DateTime? _lastMotion;
  final Set<String> _objects = {};
  int _counter = 0;

  ReviewEvent? step({
    required Frame frame,
    required MotionResult motion,
    required List<TrackedObject> tracked,
  }) {
    final now = _now();
    if (motion.motion) {
      _lastMotion = now;
      if (!_active) {
        _active = true;
        _start = now;
        _objects.clear();
      }
      for (final t in tracked) {
        _objects.add(t.label);
      }
      return null;
    }
    if (!_active) return null;
    final last = _lastMotion;
    if (last != null && now.difference(last) < endTimeout) return null;
    return _finish(now);
  }

  ReviewEvent? forceEnd() => _active ? _finish(_now()) : null;

  ReviewEvent _finish(DateTime end) {
    final event = ReviewEvent(
      id: '${camera}_${_start!.millisecondsSinceEpoch}_${_counter++}',
      camera: camera,
      startTime: _start!,
      endTime: end,
      severity: Severity.detection,
      objects: _objects.toList(),
    );
    _active = false;
    _start = null;
    _lastMotion = null;
    _objects.clear();
    return event;
  }
}
