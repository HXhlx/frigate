/// Local camera perception engine: capture, motion gating, detection,
/// tracking, review events and archive. Pure Dart, no Python.
library;

export 'src/frame.dart';
export 'src/motion/motion_gate.dart';
export 'src/detect/detection.dart';
export 'src/detect/detector_runtime.dart';
export 'src/detect/object_detector.dart';
export 'src/detect/detector_factory.dart';
export 'src/detect/onnx_detector.dart';
export 'src/detect/onnx_runtime.dart';
// Later tasks append their public exports here as the modules land.
export 'src/detect/model_manager.dart';
export 'src/track/centroid_tracker.dart';
export 'src/events/review_event.dart';
export 'src/sink.dart';
export 'src/events/event_state_machine.dart';
export 'src/archive/review_store.dart';
export 'src/archive/thumb_writer.dart';
export 'src/capture/frame_source.dart';
export 'src/capture/android_camera_frame_source.dart';
export 'src/perception_service.dart';
export 'src/retention.dart';
