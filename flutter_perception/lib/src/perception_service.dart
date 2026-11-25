import 'dart:typed_data';

import 'archive/review_store.dart';
import 'archive/thumb_writer.dart';
import 'capture/frame_source.dart';
import 'detect/detection.dart';
import 'detect/object_detector.dart';
import 'events/event_state_machine.dart';
import 'events/review_event.dart';
import 'frame.dart';
import 'motion/motion_gate.dart';
import 'sink.dart';
import 'track/centroid_tracker.dart';

/// Wires capture -> motion -> detect -> track -> events -> archive.
/// Detection failures never stop capture: the degraded path still records
/// motion events with empty object lists.
class PerceptionService {
  PerceptionService({
    required this.source,
    required this.detector,
    required this.store,
    required this.thumbWriter,
    required this.camera,
    OmiEventSink? sink,
    MotionGate? gate,
    CentroidTracker? tracker,
    EventStateMachine? stateMachine,
  })  : sink = sink ?? NullSink(),
        _gate = gate ?? MotionGate(),
        _tracker = tracker ?? CentroidTracker(),
        _sm = stateMachine ?? EventStateMachine(camera: camera);

  final FrameSource source;
  final ObjectDetector detector;
  final ReviewStore store;
  final ThumbWriter thumbWriter;
  final String camera;
  final OmiEventSink sink;
  final MotionGate _gate;
  final CentroidTracker _tracker;
  final EventStateMachine _sm;
  bool _closed = false;

  Future<void> run({int? maxFrames}) async {
    var count = 0;
    await for (final frame in source.frames()) {
      if (_closed) break;
      await _process(frame);
      count++;
      if (maxFrames != null && count >= maxFrames) break;
    }
  }

  Future<void> _process(Frame frame) async {
    final motion = _gate.evaluate(frame);
    var detections = const <Detection>[];
    var tracked = <TrackedObject>[];
    if (motion.motion) {
      if (detector.isAvailable) {
        try {
          detections = await detector.detect(frame);
          tracked = _tracker.update(detections);
        } catch (_) {
          detections = const [];
          tracked = _tracker.update(const []);
        }
      } else {
        tracked = _tracker.update(const []);
      }
    }
    final done = _sm.step(frame: frame, motion: motion, tracked: tracked);
    if (done != null) await _persist(done, frame, detections);
  }

  Future<void> _persist(
      ReviewEvent event, Frame frame, List<Detection> detections) async {
    final scaled = _downscale(frame, 320);
    final thumb = await thumbWriter.writeJpeg(scaled, boxes: detections);
    final withThumb = _withThumb(event, thumb);
    store.save(withThumb);
    sink.emit(withThumb);
  }

  ReviewEvent _withThumb(ReviewEvent e, String thumb) => ReviewEvent(
        id: e.id,
        camera: e.camera,
        startTime: e.startTime,
        endTime: e.endTime,
        severity: e.severity,
        objects: e.objects,
        description: e.description,
        thumbPath: thumb,
      );

  Frame _downscale(Frame frame, int targetWidth) {
    if (frame.width <= targetWidth) return frame;
    final scale = targetWidth / frame.width;
    final w = targetWidth;
    final h = (frame.height * scale).round();
    final out = Uint8List(w * h * 3);
    var o = 0;
    for (var y = 0; y < h; y++) {
      final sy = (y / scale).floor().clamp(0, frame.height - 1);
      for (var x = 0; x < w; x++) {
        final sx = (x / scale).floor().clamp(0, frame.width - 1);
        final s = (sy * frame.width + sx) * 3;
        out[o++] = frame.rgb[s];
        out[o++] = frame.rgb[s + 1];
        out[o++] = frame.rgb[s + 2];
      }
    }
    return Frame(rgb: out, width: w, height: h,
        timestamp: frame.timestamp, index: frame.index);
  }

  Future<void> close() async {
    _closed = true;
    final pending = _sm.forceEnd();
    if (pending != null) {
      final thumb = await thumbWriter.writeJpeg(
          Frame(rgb: Uint8List(3), width: 1, height: 1,
              timestamp: Duration.zero, index: 0));
      final withThumb = _withThumb(pending, thumb);
      store.save(withThumb);
      sink.emit(withThumb);
    }
    await source.close();
    await detector.dispose();
  }
}
