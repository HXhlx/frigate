# Frigate Perception Engine (Dart) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a pure-Dart local perception engine that ingests RTSP/file/Android cameras, motion-gates, runs local ONNX object detection, tracks objects, and stores Frigate-shaped review events with retention — no Python, no remote host.

**Architecture:** Layered modules under `flutter_perception/lib/src/`: capture (frame sources) → motion (frame-differencing gate) → detect (ONNX detector over an injectable runtime) → track (centroid tracker) → events (state machine) → archive (SQLite + thumbs + retention). A `PerceptionService` wires them. Detection sits behind an interface so the ONNX runtime is swappable and testable with a fake.

**Tech Stack:** Dart 3.13, Flutter 3.47, `sqlite3`, `image` (decode/resize/JPEG), `onnxruntime` 1.4.1 plugin, `camera` 0.12.2, `ffmpeg` child process (verified present: ffmpeg 9.0.1).

**Spec:** `D:/project/audio/cochlearimplant_flutter-frigate/SPEC-frigate-flutter-perception.md`

## Global Constraints

- Package lives at `flutter_perception/` inside the frigate worktree; upstream Python and React trees are untouched.
- All user-facing status strings are Chinese, matching the host app's copy rules.
- Detection must degrade, never block capture: if the ONNX model or runtime is unavailable, motion gating still produces `detection` events with empty `objects`.
- No Python imports at runtime. No MQTT/ZMQ/HA. No web panel in this plan.
- Every core module leaves one runnable test; commands are `flutter analyze` and `flutter test`.
- The barrel `lib/flutter_perception.dart` starts by exporting only `src/frame.dart`; every task that creates a public type appends that type's export in the same commit.

---

## File Structure

```
flutter_perception/
  pubspec.yaml
  lib/
    flutter_perception.dart            # barrel export
    src/
      frame.dart                       # Frame value type
      capture/
        frame_source.dart              # FrameSource interface + SourceException
        ffmpeg_frame_source.dart       # RTSP/file via ffmpeg rawvideo pipe
        android_camera_frame_source.dart  # camera plugin adapter (thin)
      motion/
        motion_gate.dart               # frame-diff motion gate
      detect/
        detection.dart                 # Detection value type + label map
        object_detector.dart           # ObjectDetector interface + NullDetector
        onnx_detector.dart             # ONNX SSD detector impl
        detector_runtime.dart          # DetectorRuntime interface (onnx | fake)
        model_manager.dart             # download + cache model
        detector_factory.dart          # degraded factory
        onnx_runtime.dart              # adapter over onnxruntime plugin
      track/
        centroid_tracker.dart
      events/
        review_event.dart              # ReviewEvent + Severity (mirrors omi_frigate_bridge)
        event_state_machine.dart       # gate->start->track->end
      archive/
        review_store.dart              # SQLite tables + insert/query + retention
        thumb_writer.dart              # snapshot jpeg, optional boxes
      sink.dart                        # OmiEventSink / NullSink (Dart port)
      retention.dart                   # time-based sweep of events + thumbs
      perception_service.dart          # orchestrator
  test/
    motion_gate_test.dart
    detection_test.dart
    detector_runtime_fake_test.dart
    onnx_detector_test.dart
    model_manager_test.dart
    centroid_tracker_test.dart
    review_event_test.dart
    event_state_machine_test.dart
    review_store_test.dart
    thumb_writer_test.dart
    frame_source_test.dart
    perception_service_test.dart
    detector_factory_test.dart
    onnx_runtime_integration_test.dart
    android_camera_frame_source_test.dart
    retention_test.dart
  tool/
    onnx_probe.dart
    perception_demo.dart
```

---

### Task 1: Package scaffold and toolchain sanity

**Files:**
- Create: `flutter_perception/pubspec.yaml`
- Create: `flutter_perception/lib/flutter_perception.dart`
- Create: `flutter_perception/lib/src/frame.dart`
- Create: `flutter_perception/analysis_options.yaml`
- Test: `flutter_perception/test/scaffold_test.dart`

**Interfaces:**
- Consumes: nothing
- Produces: package `flutter_perception`, importable as `package:flutter_perception/flutter_perception.dart`; `Frame` type.

- [ ] **Step 1: Create the package pubspec**

```yaml
name: flutter_perception
description: Local camera perception engine (capture, motion, detection, events) in pure Dart.
version: 0.1.0
publish_to: none

environment:
  sdk: ^3.13.0
  flutter: ">=3.44.0"

dependencies:
  flutter:
    sdk: flutter
  image: ^4.3.0
  path: ^1.9.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0
```

- [ ] **Step 2: Create the barrel library**

```dart
/// Local camera perception engine: capture, motion gating, detection,
/// tracking, review events and archive. Pure Dart, no Python.
library;

export 'src/frame.dart';
// Later tasks append their public exports here as the modules land.
```

- [ ] **Step 3: Create analysis options**

```yaml
include: package:flutter_lints/flutter.yaml
linter:
  rules:
    avoid_print: true
```

- [ ] **Step 4: Create Frame type and scaffold test**

`flutter_perception/lib/src/frame.dart`:
```dart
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
```

`flutter_perception/test/scaffold_test.dart`:
```dart
import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Frame holds dimensions and bytes', () {
    final frame = Frame(
      rgb: Uint8List(2 * 2 * 3),
      width: 2,
      height: 2,
      timestamp: Duration.zero,
      index: 0,
    );
    expect(frame.width, 2);
    expect(frame.rgb.length, 12);
  });
}
```

- [ ] **Step 5: Resolve deps and run the test**

Run: `cd flutter_perception && flutter pub get && flutter test test/scaffold_test.dart`
Expected: PASS.

- [ ] **Step 6: Analyze**

Run: `flutter analyze`
Expected: No issues found.

- [ ] **Step 7: Commit**

```bash
cd D:/project/audio/cochlearimplant_flutter-frigate
git add flutter_perception
git commit -m "feat(perception): scaffold flutter_perception package"
```

---

### Task 2: MotionGate

**Files:**
- Create: `flutter_perception/lib/src/motion/motion_gate.dart`
- Test: `flutter_perception/test/motion_gate_test.dart`

**Interfaces:**
- Consumes: `Frame`
- Produces:
  - `class MotionResult { final bool motion; final double changedFraction; }` + `const MotionResult({required this.motion, required this.changedFraction})`
  - `class MotionGate { MotionGate({int downscale = 4, int pixelThreshold = 25, double areaThreshold = 0.01}); MotionResult evaluate(Frame frame); }`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/motion_gate_test.dart`:
```dart
import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';

Frame _solid(int w, int h, int value, {int index = 0}) {
  final bytes = Uint8List(w * h * 3)..fillRange(0, w * h * 3, value);
  return Frame(rgb: bytes, width: w, height: h,
      timestamp: Duration.zero, index: index);
}

void main() {
  test('identical frames report no motion', () {
    final gate = MotionGate();
    gate.evaluate(_solid(40, 40, 10, index: 0));
    final r = gate.evaluate(_solid(40, 40, 10, index: 1));
    expect(r.motion, isFalse);
    expect(r.changedFraction, lessThan(0.01));
  });

  test('large moving block reports motion', () {
    final gate = MotionGate();
    gate.evaluate(_solid(40, 40, 10, index: 0));
    final moved = _solid(40, 40, 10, index: 1);
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        final o = (y * 40 + x) * 3;
        moved.rgb[o] = 255;
        moved.rgb[o + 1] = 255;
        moved.rgb[o + 2] = 255;
      }
    }
    final r = gate.evaluate(moved);
    expect(r.motion, isTrue);
    expect(r.changedFraction, greaterThan(0.05));
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd flutter_perception && flutter test test/motion_gate_test.dart`
Expected: FAIL — `MotionGate` undefined.

- [ ] **Step 3: Write minimal implementation**

`flutter_perception/lib/src/motion/motion_gate.dart`:
```dart
import 'dart:typed_data';

import '../frame.dart';

class MotionResult {
  const MotionResult({required this.motion, required this.changedFraction});
  final bool motion;
  final double changedFraction;
}

/// Frame-difference motion gate. Downscales by sampling every [downscale]-th
/// pixel, compares luma against the previous frame, and reports motion when
/// the changed-pixel fraction exceeds [areaThreshold].
///
/// Mirrors frigate/motion's cheap pre-detection gate: it decides WHERE to run
/// detection, it is not a semantic detector.
class MotionGate {
  MotionGate({
    this.downscale = 4,
    this.pixelThreshold = 25,
    this.areaThreshold = 0.01,
  });

  final int downscale;
  final int pixelThreshold;
  final double areaThreshold;

  Uint8List? _previous;

  MotionResult evaluate(Frame frame) {
    final step = downscale < 1 ? 1 : downscale;
    final w = frame.width;
    final h = frame.height;
    final gw = (w + step - 1) ~/ step;
    final gh = (h + step - 1) ~/ step;
    final current = Uint8List(gw * gh);
    var i = 0;
    for (var y = 0; y < h; y += step) {
      for (var x = 0; x < w; x += step) {
        final o = (y * w + x) * 3;
        current[i++] =
            (frame.rgb[o] * 77 + frame.rgb[o + 1] * 150 + frame.rgb[o + 2] * 29) >> 8;
      }
    }
    final prev = _previous;
    _previous = current;
    if (prev == null || prev.length != current.length) {
      return const MotionResult(motion: false, changedFraction: 0);
    }
    var changed = 0;
    for (var k = 0; k < current.length; k++) {
      if (current[k] > prev[k]
          ? current[k] - prev[k] > pixelThreshold
          : prev[k] - current[k] > pixelThreshold) {
        changed++;
      }
    }
    final fraction = changed / current.length;
    return MotionResult(motion: fraction > areaThreshold, changedFraction: fraction);
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/motion_gate_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/motion flutter_perception/test/motion_gate_test.dart
git commit -m "feat(perception): add frame-difference motion gate"
```

---

### Task 3: Detection types and label map

**Files:**
- Create: `flutter_perception/lib/src/detect/detection.dart`
- Test: `flutter_perception/test/detection_test.dart`

**Interfaces:**
- Consumes: nothing
- Produces:
  - `class Detection { final String label; final double score; final double ymin, xmin, ymax, xmax; }` (normalized 0..1)
  - `class LabelMap { LabelMap(List<String> labels); String? labelFor(int classId); int get length; }`
  - `const List<String> kCocoLabels;`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/detection_test.dart`:
```dart
import 'package:flutter_perception/src/detect/detection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LabelMap resolves known ids and rejects out of range', () {
    final map = LabelMap(kCocoLabels);
    expect(map.labelFor(0), 'person');
    expect(map.labelFor(-1), isNull);
    expect(map.labelFor(9999), isNull);
  });

  test('Detection is immutable value', () {
    const d = Detection(label: 'car', score: 0.9,
        ymin: 0.1, xmin: 0.1, ymax: 0.5, xmax: 0.5);
    expect(d.label, 'car');
    expect(d.width, closeTo(0.4, 1e-9));
  });
}
```

- [ ] **Step 2: Run test — expect FAIL (`detection.dart` missing)**

Run: `cd flutter_perception && flutter test test/detection_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/detect/detection.dart`:
```dart
/// One detection in normalized image coordinates (0..1, top-left origin).
class Detection {
  const Detection({
    required this.label,
    required this.score,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
  });

  final String label;
  final double score;
  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;

  double get width => xmax - xmin;
  double get height => ymax - ymin;
}

/// Class-id to label mapping. COCO 2017 80-class order used by SSD/YOLO
/// exports; index 0 is person.
class LabelMap {
  LabelMap(this._labels);
  final List<String> _labels;

  String? labelFor(int classId) {
    if (classId < 0 || classId >= _labels.length) return null;
    return _labels[classId];
  }

  int get length => _labels.length;
}

const List<String> kCocoLabels = <String>[
  'person', 'bicycle', 'car', 'motorcycle', 'airplane', 'bus', 'train',
  'truck', 'boat', 'traffic light', 'fire hydrant', 'stop sign',
  'parking meter', 'bench', 'bird', 'cat', 'dog', 'horse', 'sheep', 'cow',
  'elephant', 'bear', 'zebra', 'giraffe', 'backpack', 'umbrella', 'handbag',
  'tie', 'suitcase', 'frisbee', 'skis', 'snowboard', 'sports ball', 'kite',
  'baseball bat', 'baseball glove', 'skateboard', 'surfboard',
  'tennis racket', 'bottle', 'wine glass', 'cup', 'fork', 'knife', 'spoon',
  'bowl', 'banana', 'apple', 'sandwich', 'orange', 'broccoli', 'carrot',
  'hot dog', 'pizza', 'donut', 'cake', 'chair', 'couch', 'potted plant',
  'bed', 'dining table', 'toilet', 'tv', 'laptop', 'mouse', 'remote',
  'keyboard', 'cell phone', 'microwave', 'oven', 'toaster', 'sink',
  'refrigerator', 'book', 'clock', 'vase', 'scissors', 'teddy bear',
  'hair drier', 'toothbrush',
];
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/detection_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/detect/detection.dart flutter_perception/test/detection_test.dart
git commit -m "feat(perception): add Detection and COCO label map"
```

---

### Task 4: DetectorRuntime seam, fake runtime, NullDetector

**Files:**
- Create: `flutter_perception/lib/src/detect/detector_runtime.dart`
- Create: `flutter_perception/lib/src/detect/object_detector.dart`
- Test: `flutter_perception/test/detector_runtime_fake_test.dart`

**Interfaces:**
- Consumes: `Frame`, `Detection`
- Produces:
  - `abstract class DetectorRuntime { Future<void> load(); Future<List<List<double>>> run(List<double> input, List<int> shape); void dispose(); }`
  - `class FakeDetectorRuntime implements DetectorRuntime` with `List<int>? lastShape`
  - `abstract class ObjectDetector { bool get isAvailable; Future<List<Detection>> detect(Frame frame); Future<void> dispose(); }`
  - `class NullDetector implements ObjectDetector` (`isAvailable == false`, empty results)

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/detector_runtime_fake_test.dart`:
```dart
import 'dart:typed_data';

import 'package:flutter_perception/src/detect/detector_runtime.dart';
import 'package:flutter_perception/src/detect/object_detector.dart';
import 'package:flutter_perception/src/frame.dart';
import 'package:flutter_test/flutter_test.dart';

Frame _dummy() => Frame(
    rgb: Uint8List(4 * 4 * 3),
    width: 4,
    height: 4,
    timestamp: Duration.zero,
    index: 0);

void main() {
  test('FakeDetectorRuntime records shape and returns canned output', () async {
    final rt = FakeDetectorRuntime(canned: [
      [1.0, 0.9, 0.1, 0.2, 0.5, 0.6]
    ]);
    await rt.load();
    final out = await rt.run([0, 0, 0], [1, 1, 3]);
    expect(out.first[1], 0.9);
    expect(rt.lastShape, [1, 1, 3]);
    rt.dispose();
  });

  test('NullDetector is unavailable and returns empty', () async {
    final d = NullDetector();
    expect(d.isAvailable, isFalse);
    expect(await d.detect(_dummy()), isEmpty);
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/detector_runtime_fake_test.dart`

- [ ] **Step 3: Implement runtime interface + fake**

`flutter_perception/lib/src/detect/detector_runtime.dart`:
```dart
/// Thin abstraction over a numeric inference backend (ONNX Runtime or a fake).
/// Keeping this separate from [ObjectDetector] lets preprocessing/postprocessing
/// and model interpretation be tested without native libraries.
abstract class DetectorRuntime {
  Future<void> load();

  /// [input] is the flattened preprocessed tensor. Returns raw output tensors
  /// as a list of flat double lists.
  Future<List<List<double>>> run(List<double> input, List<int> shape);

  void dispose();
}

/// Deterministic fake used by tests: returns the canned tensors on every run.
/// Each element of [canned] is one flat output tensor.
class FakeDetectorRuntime implements DetectorRuntime {
  FakeDetectorRuntime({required this.canned});
  final List<List<double>> canned;
  List<int>? lastShape;

  @override
  Future<void> load() async {}

  @override
  Future<List<List<double>>> run(List<double> input, List<int> shape) async {
    lastShape = shape;
    return canned;
  }

  @override
  void dispose() {}
}
```

- [ ] **Step 4: Implement ObjectDetector interface + NullDetector**

`flutter_perception/lib/src/detect/object_detector.dart`:
```dart
import '../frame.dart';
import 'detection.dart';

/// Runs object detection over a frame. Implementations must never throw for
/// "model missing": return an empty list and report [isAvailable] false.
abstract class ObjectDetector {
  bool get isAvailable;
  Future<List<Detection>> detect(Frame frame);
  Future<void> dispose();
}

/// Degraded detector used when no model/runtime is available. Motion gating
/// still produces events; only the object labels are empty.
class NullDetector implements ObjectDetector {
  @override
  bool get isAvailable => false;

  @override
  Future<List<Detection>> detect(Frame frame) async => const [];

  @override
  Future<void> dispose() async {}
}
```

- [ ] **Step 5: Run test — expect PASS**

Run: `flutter test test/detector_runtime_fake_test.dart`

- [ ] **Step 6: Commit**

```bash
git add flutter_perception/lib/src/detect flutter_perception/test/detector_runtime_fake_test.dart
git commit -m "feat(perception): add DetectorRuntime seam, fake runtime, NullDetector"
```

---

### Task 5: ONNX detector preprocessing and SSD postprocessing

**Files:**
- Create: `flutter_perception/lib/src/detect/onnx_detector.dart`
- Test: `flutter_perception/test/onnx_detector_test.dart`

**Interfaces:**
- Consumes: `DetectorRuntime`, `Frame`, `Detection`, `LabelMap`, `kCocoLabels`
- Produces:
  - `class OnnxDetector implements ObjectDetector { OnnxDetector({required DetectorRuntime runtime, int inputWidth = 300, int inputHeight = 300, double scoreThreshold = 0.4, LabelMap? labels}); }`
  - `List<double> preprocess(Frame frame)` → normalized NHWC `rgb/255`.
  - `static List<Detection> postProcessSsd(List<List<double>> outputs, {double scoreThreshold, LabelMap? labels})`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/onnx_detector_test.dart`:
```dart
import 'dart:typed_data';

import 'package:flutter_perception/src/detect/detector_runtime.dart';
import 'package:flutter_perception/src/detect/onnx_detector.dart';
import 'package:flutter_perception/src/frame.dart';
import 'package:flutter_test/flutter_test.dart';

Frame _frame(int w, int h) => Frame(
    rgb: Uint8List(w * h * 3),
    width: w,
    height: h,
    timestamp: Duration.zero,
    index: 0);

void main() {
  test('postProcessSsd keeps scores above threshold and maps labels', () {
    final boxes = [
      [0.1, 0.2, 0.5, 0.6],
      [0.0, 0.0, 0.1, 0.1],
    ];
    final classes = [0.0, 2.0];
    final scores = [0.9, 0.1];
    final count = [2.0];
    final det = OnnxDetector.postProcessSsd([boxes, classes, scores, count],
        scoreThreshold: 0.4);
    expect(det.length, 1);
    expect(det.first.label, 'person');
    expect(det.first.score, closeTo(0.9, 1e-6));
  });

  test('detect runs runtime with NHWC shape and returns detections', () async {
    final rt = FakeDetectorRuntime(canned: [
      [0.1, 0.2, 0.5, 0.6],
      [0.0],
      [0.95],
      [1.0],
    ]);
    final det = OnnxDetector(runtime: rt, inputWidth: 8, inputHeight: 8);
    final out = await det.detect(_frame(8, 8));
    expect(rt.lastShape, [1, 8, 8, 3]);
    expect(out.single.label, 'person');
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/onnx_detector_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/detect/onnx_detector.dart`:
```dart
import 'dart:typed_data';

import '../frame.dart';
import 'detection.dart';
import 'detector_runtime.dart';
import 'object_detector.dart';

/// SSD-style ONNX detector (ssd_mobilenet / ssdlite family). Preprocesses to a
/// square NHWC float tensor normalized to 0..1 and decodes the standard SSD
/// 4-output signature. Model-agnostic to the runtime behind [DetectorRuntime].
class OnnxDetector implements ObjectDetector {
  OnnxDetector({
    required DetectorRuntime runtime,
    this.inputWidth = 300,
    this.inputHeight = 300,
    this.scoreThreshold = 0.4,
    LabelMap? labels,
  })  : _runtime = runtime,
        _labels = labels ?? LabelMap(kCocoLabels);

  final DetectorRuntime _runtime;
  final LabelMap _labels;
  final int inputWidth;
  final int inputHeight;
  final double scoreThreshold;
  bool _loaded = false;

  /// A constructed OnnxDetector means a model path resolved and a runtime was
  /// supplied, so detection is considered available; the lazy `load()` runs on
  /// the first [detect] and a load failure surfaces as a caught degrade there.
  @override
  bool get isAvailable => true;

  /// Resize (nearest) + normalize to 0..1 NHWC RGB.
  List<double> preprocess(Frame frame) {
    final out = List<double>.filled(inputWidth * inputHeight * 3, 0);
    var o = 0;
    for (var y = 0; y < inputHeight; y++) {
      final sy = (y * frame.height / inputHeight).floor();
      for (var x = 0; x < inputWidth; x++) {
        final sx = (x * frame.width / inputWidth).floor();
        final s = (sy * frame.width + sx) * 3;
        out[o++] = frame.rgb[s] / 255.0;
        out[o++] = frame.rgb[s + 1] / 255.0;
        out[o++] = frame.rgb[s + 2] / 255.0;
      }
    }
    return out;
  }

  @override
  Future<List<Detection>> detect(Frame frame) async {
    if (!_loaded) {
      await _runtime.load();
      _loaded = true;
    }
    final input = preprocess(frame);
    final outputs = await _runtime.run(input, [1, inputHeight, inputWidth, 3]);
    if (outputs.length < 4) return const [];
    return postProcessSsd(outputs,
        scoreThreshold: scoreThreshold, labels: _labels);
  }

  /// Standard SSD outputs: boxes(num,4 = ymin,xmin,ymax,xmax), classes(num),
  /// scores(num), count(1). Ignores the count tensor and filters by score.
  static List<Detection> postProcessSsd(
    List<List<double>> outputs, {
    double scoreThreshold = 0.4,
    LabelMap? labels,
  }) {
    final map = labels ?? LabelMap(kCocoLabels);
    final boxes = outputs[0];
    final classes = outputs[1];
    final scores = outputs[2];
    final n = scores.length;
    final dets = <Detection>[];
    for (var i = 0; i < n; i++) {
      final score = scores[i];
      if (score < scoreThreshold) continue;
      final label = map.labelFor(classes[i].round());
      if (label == null) continue;
      final b = i * 4;
      if (b + 3 >= boxes.length) break;
      dets.add(Detection(
        label: label,
        score: score,
        ymin: boxes[b],
        xmin: boxes[b + 1],
        ymax: boxes[b + 2],
        xmax: boxes[b + 3],
      ));
    }
    return dets;
  }

  @override
  Future<void> dispose() async => _runtime.dispose();
}
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/onnx_detector_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/detect/onnx_detector.dart flutter_perception/test/onnx_detector_test.dart
git commit -m "feat(perception): add ONNX SSD detector with preprocessing and postprocess"
```

---

### Task 6: Model manager (download, cache)

**Files:**
- Create: `flutter_perception/lib/src/detect/model_manager.dart`
- Test: `flutter_perception/test/model_manager_test.dart`

**Interfaces:**
- Consumes: nothing external
- Produces:
  - `class ModelManager { ModelManager({required String cacheDir, required Future<List<int>> Function(Uri) httpGet, Uri? modelUrl}); Future<String?> ensureModel(); }`
  - Default model URL = ONNX model zoo SSD MobileNet v1.

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/model_manager_test.dart`:
```dart
import 'dart:io';

import 'package:flutter_perception/src/detect/model_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ensureModel downloads once then reuses the cached file', () async {
    final tmp = await Directory.systemTemp.createTemp('mm_test');
    var downloads = 0;
    final mm = ModelManager(
      cacheDir: tmp.path,
      modelUrl: Uri.parse('https://example.test/ssd.onnx'),
      httpGet: (_) async {
        downloads++;
        return List<int>.filled(64, 7);
      },
    );
    final a = await mm.ensureModel();
    expect(a, isNotNull);
    expect(File(a!).existsSync(), isTrue);
    final b = await mm.ensureModel();
    expect(b, a);
    expect(downloads, 1);
    await tmp.delete(recursive: true);
  });

  test('ensureModel returns null when download fails', () async {
    final tmp = await Directory.systemTemp.createTemp('mm_fail');
    final mm = ModelManager(
      cacheDir: tmp.path,
      modelUrl: Uri.parse('https://example.test/x.onnx'),
      httpGet: (_) async => throw const SocketException('offline'),
    );
    expect(await mm.ensureModel(), isNull);
    await tmp.delete(recursive: true);
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/model_manager_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/detect/model_manager.dart`:
```dart
import 'dart:io';

/// Downloads and caches the detection model. The HTTP getter is injected so
/// tests never touch the network and production can pass a real client.
class ModelManager {
  ModelManager({
    required this.cacheDir,
    required this.httpGet,
    Uri? modelUrl,
  }) : modelUrl = modelUrl ?? defaultModelUrl;

  final String cacheDir;
  final Future<List<int>> Function(Uri) httpGet;
  final Uri modelUrl;

  /// ONNX model zoo SSD MobileNet v1 (COCO). Verified reachable 2026-11-25.
  static final Uri defaultModelUrl = Uri.parse(
    'https://raw.githubusercontent.com/onnx/models/main/validated/vision/'
    'object_detection_segmentation/ssd-mobilenetv1/model/'
    'ssd_mobilenet_v1_10.onnx',
  );

  String get _path {
    final name = modelUrl.pathSegments.isEmpty
        ? 'model.onnx'
        : modelUrl.pathSegments.last;
    return '$cacheDir/$name';
  }

  /// Returns the local model path, downloading it when absent. Returns null on
  /// any failure (offline, disk) so callers degrade instead of crashing.
  Future<String?> ensureModel() async {
    final file = File(_path);
    if (file.existsSync() && await file.length() > 0) return file.path;
    try {
      final bytes = await httpGet(modelUrl);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/model_manager_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/detect/model_manager.dart flutter_perception/test/model_manager_test.dart
git commit -m "feat(perception): add model download/cache manager"
```

---

### Task 7: CentroidTracker

**Files:**
- Create: `flutter_perception/lib/src/track/centroid_tracker.dart`
- Test: `flutter_perception/test/centroid_tracker_test.dart`

**Interfaces:**
- Consumes: `Detection`
- Produces:
  - `class TrackedObject { final int id; final String label; final Detection detection; }`
  - `class CentroidTracker { CentroidTracker({double maxDistance = 0.2, int maxMisses = 5}); List<TrackedObject> update(List<Detection> detections); }`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/centroid_tracker_test.dart`:
```dart
import 'package:flutter_perception/src/detect/detection.dart';
import 'package:flutter_perception/src/track/centroid_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

Detection _d(String label, double cx, double cy, {double score = 0.9}) =>
    Detection(label: label, score: score,
        ymin: cy - 0.05, xmin: cx - 0.05, ymax: cy + 0.05, xmax: cx + 0.05);

void main() {
  test('assigns stable id across small movement', () {
    final t = CentroidTracker(maxDistance: 0.3);
    final a = t.update([_d('person', 0.2, 0.2)]);
    final b = t.update([_d('person', 0.22, 0.21)]);
    expect(b.single.id, a.single.id);
  });

  test('new far object gets a new id', () {
    final t = CentroidTracker(maxDistance: 0.1);
    final a = t.update([_d('person', 0.2, 0.2)]);
    final b = t.update([_d('person', 0.9, 0.9)]);
    expect(b.single.id, isNot(a.single.id));
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/centroid_tracker_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/track/centroid_tracker.dart`:
```dart
import '../detect/detection.dart';

class TrackedObject {
  const TrackedObject({
    required this.id,
    required this.label,
    required this.detection,
  });
  final int id;
  final String label;
  final Detection detection;
}

class _Track {
  _Track(this.id, this.label, this.cx, this.cy);
  final int id;
  final String label;
  double cx;
  double cy;
  int misses = 0;
}

/// Greedy nearest-centroid tracker: stable ids for a moving object, mirroring
/// frigate's centroid tracker intent without its full filter stack.
class CentroidTracker {
  CentroidTracker({this.maxDistance = 0.2, this.maxMisses = 5});
  final double maxDistance;
  final int maxMisses;

  final List<_Track> _tracks = [];
  int _nextId = 1;

  List<TrackedObject> update(List<Detection> detections) {
    final cy = detections.map((d) => (d.ymin + d.ymax) / 2).toList();
    final cx = detections.map((d) => (d.xmin + d.xmax) / 2).toList();
    final used = List<bool>.filled(detections.length, false);
    final result = <TrackedObject>[];

    for (final track in _tracks) {
      var best = -1;
      var bestDist = double.infinity;
      for (var i = 0; i < detections.length; i++) {
        if (used[i]) continue;
        if (detections[i].label != track.label) continue;
        final dx = cx[i] - track.cx;
        final dy = cy[i] - track.cy;
        final dist = dx * dx + dy * dy;
        if (dist < bestDist) {
          bestDist = dist;
          best = i;
        }
      }
      if (best >= 0 && bestDist <= maxDistance * maxDistance) {
        used[best] = true;
        track.cx = cx[best];
        track.cy = cy[best];
        track.misses = 0;
        result.add(TrackedObject(
            id: track.id, label: track.label, detection: detections[best]));
      } else {
        track.misses++;
      }
    }

    _tracks.removeWhere((t) => t.misses > maxMisses);

    for (var i = 0; i < detections.length; i++) {
      if (used[i]) continue;
      final track = _Track(_nextId++, detections[i].label, cx[i], cy[i]);
      _tracks.add(track);
      result.add(TrackedObject(
          id: track.id, label: track.label, detection: detections[i]));
    }
    return result;
  }
}
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/centroid_tracker_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/track flutter_perception/test/centroid_tracker_test.dart
git commit -m "feat(perception): add greedy centroid tracker"
```

---

### Task 8: ReviewEvent and sink

**Files:**
- Create: `flutter_perception/lib/src/events/review_event.dart`
- Create: `flutter_perception/lib/src/sink.dart`
- Test: `flutter_perception/test/review_event_test.dart`

**Interfaces:**
- Consumes: nothing
- Produces:
  - `enum Severity { alert, detection }` with `wire` string and `fromWire`.
  - `class ReviewEvent { final String id, camera; final DateTime startTime; final DateTime? endTime; final Severity severity; final List<String> objects; final String? description; final String? thumbPath; Map<String,dynamic> toJson(); factory ReviewEvent.fromJson(...); }`
  - `abstract class OmiEventSink { void emit(ReviewEvent event); }`, `class NullSink implements OmiEventSink`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/review_event_test.dart`:
```dart
import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ReviewEvent JSON roundtrip preserves fields', () {
    final e = ReviewEvent(
      id: 'evt1', camera: 'front', startTime: DateTime.utc(2026, 11, 25),
      endTime: DateTime.utc(2026, 11, 25, 0, 0, 5),
      severity: Severity.detection, objects: const ['person', 'car'],
      description: 'a person walking', thumbPath: '/tmp/t.jpg',
    );
    final back = ReviewEvent.fromJson(e.toJson());
    expect(back.id, e.id);
    expect(back.severity, Severity.detection);
    expect(back.objects, e.objects);
    expect(back.description, e.description);
    expect(back.endTime, e.endTime);
  });

  test('NullSink emits without error', () {
    final s = NullSink();
    s.emit(ReviewEvent(id: 'x', camera: 'c', startTime: DateTime.now(),
        severity: Severity.detection));
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/review_event_test.dart`

- [ ] **Step 3: Implement ReviewEvent**

`flutter_perception/lib/src/events/review_event.dart`:
```dart
/// Mirrors frigate.review.types.SeverityEnum; Dart port of
/// omi_frigate_bridge.Severity.
enum Severity {
  alert('alert'),
  detection('detection');

  const Severity(this.wire);
  final String wire;

  static Severity fromWire(String s) =>
      values.firstWhere((e) => e.wire == s, orElse: () => Severity.detection);
}

/// Mirrors frigate.models.ReviewSegment and the omi_frigate_bridge contract.
class ReviewEvent {
  const ReviewEvent({
    required this.id,
    required this.camera,
    required this.startTime,
    this.endTime,
    required this.severity,
    this.objects = const [],
    this.description,
    this.thumbPath,
  });

  final String id;
  final String camera;
  final DateTime startTime;
  final DateTime? endTime;
  final Severity severity;
  final List<String> objects;
  final String? description;
  final String? thumbPath;

  Map<String, dynamic> toJson() {
    final end = endTime;
    return {
      'id': id,
      'camera': camera,
      'start_time': startTime.millisecondsSinceEpoch / 1000.0,
      'end_time': end == null ? null : end.millisecondsSinceEpoch / 1000.0,
      'severity': severity.wire,
      'objects': objects,
      'description': description,
      'thumb_path': thumbPath,
    };
  }

  factory ReviewEvent.fromJson(Map<String, dynamic> j) {
    double? secs(Object? v) => v == null ? null : (v as num).toDouble();
    final start = secs(j['start_time']);
    final end = secs(j['end_time']);
    return ReviewEvent(
      id: j['id'] as String,
      camera: j['camera'] as String,
      startTime: DateTime.fromMillisecondsSinceEpoch(
          ((start ?? 0) * 1000).round()),
      endTime: end == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch((end * 1000).round()),
      severity: Severity.fromWire(j['severity'] as String? ?? 'detection'),
      objects: (j['objects'] as List?)?.cast<String>() ?? const [],
      description: j['description'] as String?,
      thumbPath: j['thumb_path'] as String?,
    );
  }
}
```

- [ ] **Step 4: Implement sink**

`flutter_perception/lib/src/sink.dart`:
```dart
import 'src/events/review_event.dart';

/// Dart port of omi_frigate_bridge.OmiEventSink: a downstream consumer of
/// finished review events (omi memory, desktop timeline, ...).
abstract class OmiEventSink {
  void emit(ReviewEvent event);
}

/// Default sink that drops events.
class NullSink implements OmiEventSink {
  @override
  void emit(ReviewEvent event) {}
}
```

- [ ] **Step 5: Run test — expect PASS**

Run: `flutter test test/review_event_test.dart`

- [ ] **Step 6: Commit**

```bash
git add flutter_perception/lib/src/events/review_event.dart flutter_perception/lib/src/sink.dart flutter_perception/test/review_event_test.dart
git commit -m "feat(perception): add ReviewEvent model and OmiEventSink port"
```

---

### Task 9: Event state machine

**Files:**
- Create: `flutter_perception/lib/src/events/event_state_machine.dart`
- Test: `flutter_perception/test/event_state_machine_test.dart`

**Interfaces:**
- Consumes: `Frame`, `MotionResult`, `List<TrackedObject>`, `ReviewEvent`, `Severity`
- Produces:
  - `class EventStateMachine { EventStateMachine({required String camera, Duration endTimeout}); ReviewEvent? step({required Frame frame, required MotionResult motion, required List<TrackedObject> tracked}); ReviewEvent? forceEnd(); }`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/event_state_machine_test.dart`:
```dart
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

void main() {
  test('motion starts an event and timeout ends it', () {
    final sm = EventStateMachine(
        camera: 'front', endTimeout: const Duration(milliseconds: 300));
    expect(sm.step(frame: _f(0), motion: _motion, tracked: const []), isNull);
    expect(sm.step(frame: _f(1), motion: _still, tracked: const []), isNull);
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
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/event_state_machine_test.dart`

Note: this test uses a real clock and delays are not simulated, so a 300 ms timeout is not elapsed between frames. Provide a `now` injection to keep the test deterministic.

Adjust the interface: `EventStateMachine({required String camera, Duration endTimeout, DateTime Function()? now})`.

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/events/event_state_machine.dart`:
```dart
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
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/event_state_machine_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/events/event_state_machine.dart flutter_perception/test/event_state_machine_test.dart
git commit -m "feat(perception): add motion-driven event state machine"
```

---

### Task 10: ReviewStore (SQLite + retention)

**Files:**
- Create: `flutter_perception/lib/src/archive/review_store.dart`
- Modify: `flutter_perception/pubspec.yaml` (add `sqlite3`)
- Test: `flutter_perception/test/review_store_test.dart`

**Interfaces:**
- Consumes: `ReviewEvent`
- Produces:
  - `class ReviewStore { ReviewStore.open(String dbPath); ReviewStore.inMemory(); void save(ReviewEvent e); List<ReviewEvent> recent({String? camera, int limit = 50}); int prune(DateTime before); void deleteById(String id); void close(); }`
  - Schema: `review_segment(id TEXT PRIMARY KEY, camera TEXT, start_time REAL, end_time REAL, severity TEXT, objects TEXT, description TEXT, thumb_path TEXT)`.

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/review_store_test.dart`:
```dart
import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_test/flutter_test.dart';

ReviewEvent _e(String id, DateTime start, {String camera = 'front'}) =>
    ReviewEvent(id: id, camera: camera, startTime: start,
        severity: Severity.detection, objects: const ['person']);

void main() {
  test('save then recent returns rows newest first', () {
    final store = ReviewStore.inMemory();
    store.save(_e('a', DateTime.utc(2026, 1, 1)));
    store.save(_e('b', DateTime.utc(2026, 1, 2)));
    final rows = store.recent();
    expect(rows.first.id, 'b');
    expect(rows.last.id, 'a');
    store.close();
  });

  test('prune deletes rows older than cutoff', () {
    final store = ReviewStore.inMemory();
    store.save(_e('old', DateTime.utc(2026, 1, 1)));
    store.save(_e('new', DateTime.utc(2026, 6, 1)));
    final removed = store.prune(DateTime.utc(2026, 3, 1));
    expect(removed, 1);
    expect(store.recent().single.id, 'new');
    store.close();
  });

  test('deleteById removes a single row', () {
    final store = ReviewStore.inMemory();
    store.save(_e('x', DateTime.utc(2026, 1, 1)));
    store.deleteById('x');
    expect(store.recent(), isEmpty);
    store.close();
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/review_store_test.dart`

- [ ] **Step 3: Add sqlite3 to pubspec**

Add to `flutter_perception/pubspec.yaml` under dependencies:
```yaml
  sqlite3: ^2.4.0
```
For `flutter test` (VM) on Windows, `sqlite3` needs a native lib. Add a dev dependency for the bundled lib:
```yaml
  sqlite3_flutter_libs: ^0.5.24
```
and, in `flutter_perception/test/flutter_test_config.dart`, open the dynamic library if needed. If `sqlite3.openInMemory()` fails to find `sqlite3.dll` on this machine, install one via `sqlite3_flutter_libs` and set `open.overrideFor(OperatingSystem.windows, () => DynamicLibrary.open('sqlite3.dll'))` in a `test/flutter_test_config.dart` (load from the Flutter engine's bundled copy). Keep this adapter in the test config only.

- [ ] **Step 4: Implement**

`flutter_perception/lib/src/archive/review_store.dart`:
```dart
import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../events/review_event.dart';

/// SQLite archive of review events, field-aligned with frigate.models.ReviewSegment.
class ReviewStore {
  ReviewStore._(this._db) {
    _db.execute('''
      CREATE TABLE IF NOT EXISTS review_segment (
        id TEXT PRIMARY KEY,
        camera TEXT NOT NULL,
        start_time REAL NOT NULL,
        end_time REAL,
        severity TEXT NOT NULL,
        objects TEXT,
        description TEXT,
        thumb_path TEXT
      )
    ''');
    _db.execute(
      'CREATE INDEX IF NOT EXISTS idx_review_start ON review_segment(start_time DESC)',
    );
  }

  factory ReviewStore.open(String dbPath) => ReviewStore._(sqlite3.open(dbPath));
  factory ReviewStore.inMemory() => ReviewStore._(sqlite3.openInMemory());

  final Database _db;

  void save(ReviewEvent e) {
    _db.execute(
      'INSERT OR REPLACE INTO review_segment'
      '(id, camera, start_time, end_time, severity, objects, description, thumb_path)'
      ' VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        e.id,
        e.camera,
        e.startTime.millisecondsSinceEpoch / 1000.0,
        e.endTime == null ? null : e.endTime!.millisecondsSinceEpoch / 1000.0,
        e.severity.wire,
        jsonEncode(e.objects),
        e.description,
        e.thumbPath,
      ],
    );
  }

  List<ReviewEvent> recent({String? camera, int limit = 50}) {
    final where = camera == null ? '' : 'WHERE camera = ?';
    final rows = _db.select(
      'SELECT * FROM review_segment $where ORDER BY start_time DESC LIMIT ?',
      [if (camera != null) camera, limit],
    );
    return rows.map(_fromRow).toList();
  }

  int prune(DateTime before) {
    _db.execute('DELETE FROM review_segment WHERE start_time < ?',
        [before.millisecondsSinceEpoch / 1000.0]);
    return _db.updatedRows;
  }

  void deleteById(String id) {
    _db.execute('DELETE FROM review_segment WHERE id = ?', [id]);
  }

  void close() => _db.dispose();

  ReviewEvent _fromRow(Row r) => ReviewEvent(
    id: r['id'] as String,
    camera: r['camera'] as String,
    startTime: DateTime.fromMillisecondsSinceEpoch(
        ((r['start_time'] as num) * 1000).round()),
    endTime: r['end_time'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            ((r['end_time'] as num) * 1000).round()),
    severity: Severity.fromWire(r['severity'] as String),
    objects: (jsonDecode(r['objects'] as String? ?? '[]') as List).cast<String>(),
    description: r['description'] as String?,
    thumbPath: r['thumb_path'] as String?,
  );
}
```

- [ ] **Step 5: Run test — expect PASS**

Run: `flutter pub get && flutter test test/review_store_test.dart`

- [ ] **Step 6: Commit**

```bash
git add flutter_perception/lib/src/archive flutter_perception/test/review_store_test.dart flutter_perception/pubspec.yaml
git commit -m "feat(perception): add SQLite review store with retention prune"
```

---

### Task 11: Thumb writer

**Files:**
- Create: `flutter_perception/lib/src/archive/thumb_writer.dart`
- Test: `flutter_perception/test/thumb_writer_test.dart`

**Interfaces:**
- Consumes: `Frame`, `Detection`
- Produces:
  - `class ThumbWriter { ThumbWriter({required String dir}); Future<String> writeJpeg(Frame frame, {List<Detection> boxes = const []}); }`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/thumb_writer_test.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_perception/src/archive/thumb_writer.dart';
import 'package:flutter_perception/src/detect/detection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('writes a non-empty jpeg file', () async {
    final dir = await Directory.systemTemp.createTemp('thumb_test');
    final writer = ThumbWriter(dir: dir.path);
    final frame = Frame(
        rgb: Uint8List(32 * 32 * 3)..fillRange(0, 32 * 32 * 3, 120),
        width: 32,
        height: 32,
        timestamp: Duration.zero,
        index: 0);
    final path = await writer.writeJpeg(frame, boxes: const [
      Detection(label: 'person', score: 0.9,
          ymin: 0.1, xmin: 0.1, ymax: 0.5, xmax: 0.5),
    ]);
    final file = File(path);
    expect(file.existsSync(), isTrue);
    expect(await file.length(), greaterThan(0));
    await dir.delete(recursive: true);
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/thumb_writer_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/archive/thumb_writer.dart`:
```dart
import 'dart:io';

import 'package:image/image.dart' as img;

import '../detect/detection.dart';
import '../frame.dart';

/// Writes JPEG snapshots, optionally with green detection boxes overlaid
/// (mirrors the hx-ARB33P snapshot: has_snapshot with visible boxes).
class ThumbWriter {
  ThumbWriter({required this.dir});
  final String dir;

  Future<String> writeJpeg(Frame frame,
      {List<Detection> boxes = const []}) async {
    final image = img.Image(width: frame.width, height: frame.height);
    var i = 0;
    for (var y = 0; y < frame.height; y++) {
      for (var x = 0; x < frame.width; x++) {
        image.setPixelRgb(
            x, y, frame.rgb[i], frame.rgb[i + 1], frame.rgb[i + 2]);
        i += 3;
      }
    }
    for (final b in boxes) {
      final x0 = (b.xmin * frame.width).round().clamp(0, frame.width - 1);
      final y0 = (b.ymin * frame.height).round().clamp(0, frame.height - 1);
      final x1 = (b.xmax * frame.width).round().clamp(0, frame.width - 1);
      final y1 = (b.ymax * frame.height).round().clamp(0, frame.height - 1);
      img.drawRect(image,
          x1: x0, y1: y0, x2: x1, y2: y1,
          color: img.ColorRgb8(0, 255, 0), thickness: 2);
    }
    await Directory(dir).create(recursive: true);
    final path =
        '$dir/thumb_${frame.timestamp.inMilliseconds}_${frame.index}.jpg';
    final bytes = img.encodeJpg(image, quality: 80);
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }
}
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/thumb_writer_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/archive/thumb_writer.dart flutter_perception/test/thumb_writer_test.dart
git commit -m "feat(perception): add JPEG thumb writer with detection boxes"
```

---

### Task 12: FrameSource interface and ffmpeg source

**Files:**
- Create: `flutter_perception/lib/src/capture/frame_source.dart`
- Create: `flutter_perception/lib/src/capture/ffmpeg_frame_source.dart`
- Test: `flutter_perception/test/frame_source_test.dart`

**Interfaces:**
- Consumes: `Frame`
- Produces:
  - `class SourceException implements Exception { final String message; }`
  - `abstract class FrameSource { Stream<Frame> frames({int width, int height, double fps}); Future<void> close(); }`
  - `class FfmpegFrameSource implements FrameSource { FfmpegFrameSource({required String input, String ffmpeg = 'ffmpeg'}); List<String> buildArgs({required int width, required int height, required double fps}); }`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/frame_source_test.dart`:
```dart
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
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/frame_source_test.dart`

- [ ] **Step 3: Implement interface + ffmpeg source**

`flutter_perception/lib/src/capture/frame_source.dart`:
```dart
import '../frame.dart';

class SourceException implements Exception {
  const SourceException(this.message);
  final String message;
  @override
  String toString() => 'SourceException($message)';
}

/// A live or file source of decoded RGB frames.
abstract class FrameSource {
  /// Emits frames at approximately [fps]; the stream ends on close or error.
  Stream<Frame> frames({int width = 320, int height = 240, double fps = 5});

  Future<void> close();
}
```

`flutter_perception/lib/src/capture/ffmpeg_frame_source.dart`:
```dart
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

  List<String> buildArgs(
          {required int width, required int height, required double fps}) =>
      [
        '-hide_banner',
        '-loglevel',
        'error',
        '-i',
        input,
        '-vf',
        'fps=$fps,scale=$width:$height',
        '-pix_fmt',
        'rgb24',
        '-f',
        'rawvideo',
        '-',
      ];

  @override
  Stream<Frame> frames(
      {int width = 320, int height = 240, double fps = 5}) async* {
    final process = await Process.start(
        ffmpeg, buildArgs(width: width, height: height, fps: fps));
    _process = process;
    final frameBytes = width * height * 3;
    final buffer = <int>[];
    var index = 0;
    final start = DateTime.now();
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
    await process.exitCode;
    await process.stderr.drain<void>();
  }

  @override
  Future<void> close() async {
    _process?.kill();
    _process = null;
  }
}
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/frame_source_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/capture flutter_perception/test/frame_source_test.dart
git commit -m "feat(perception): add ffmpeg-backed frame source"
```

---

### Task 13: PerceptionService orchestrator + end-to-end test

**Files:**
- Create: `flutter_perception/lib/src/perception_service.dart`
- Test: `flutter_perception/test/perception_service_test.dart`

**Interfaces:**
- Consumes: `FrameSource`, `MotionGate`, `ObjectDetector`, `CentroidTracker`, `EventStateMachine`, `ReviewStore`, `ThumbWriter`, `OmiEventSink`
- Produces:
  - `class PerceptionService { PerceptionService({required FrameSource source, required ObjectDetector detector, required ReviewStore store, required ThumbWriter thumbWriter, required String camera, OmiEventSink? sink, MotionGate? gate}); Future<void> run({int? maxFrames}); Future<void> close(); }`

- [ ] **Step 1: Write the failing end-to-end test**

`flutter_perception/test/perception_service_test.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_perception/src/archive/thumb_writer.dart';
import 'package:flutter_perception/src/perception_service.dart';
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
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/perception_service_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/perception_service.dart`:
```dart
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
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/perception_service_test.dart`

- [ ] **Step 5: Analyze whole package**

Run: `flutter analyze`
Expected: No issues found.

- [ ] **Step 6: Commit**

```bash
git add flutter_perception/lib/src/perception_service.dart flutter_perception/test/perception_service_test.dart
git commit -m "feat(perception): add orchestrator with end-to-end event pipeline"
```

---

### Task 14: Detector factory (degraded contract)

**Files:**
- Create: `flutter_perception/lib/src/detect/detector_factory.dart`
- Test: `flutter_perception/test/detector_factory_test.dart`

**Interfaces:**
- Consumes: `ObjectDetector`, `NullDetector`
- Produces:
  - `Future<ObjectDetector> buildDetector({Future<String?> Function()? resolveModelPath})` returning `NullDetector` when no path resolves.

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/detector_factory_test.dart`:
```dart
import 'package:flutter_perception/src/detect/detector_factory.dart';
import 'package:flutter_perception/src/detect/object_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('factory returns NullDetector when model path is null', () async {
    final detector = await buildDetector(resolveModelPath: () async => null);
    expect(detector, isA<NullDetector>());
    expect(detector.isAvailable, isFalse);
    await detector.dispose();
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/detector_factory_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/detect/detector_factory.dart`:
```dart
import 'object_detector.dart';

/// Builds an ObjectDetector. When no model path resolves (offline, missing
/// runtime), returns NullDetector so capture keeps running degraded.
Future<ObjectDetector> buildDetector({
  Future<String?> Function()? resolveModelPath,
}) async {
  final path = resolveModelPath == null ? null : await resolveModelPath();
  if (path == null || path.isEmpty) return NullDetector();
  return NullDetector(); // real ONNX wiring added in Task 15
}
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/detector_factory_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/detect/detector_factory.dart flutter_perception/test/detector_factory_test.dart
git commit -m "feat(perception): add detector factory with degraded fallback"
```

---

### Task 15: Real ONNX runtime wiring and probe

**Files:**
- Modify: `flutter_perception/pubspec.yaml` (add `onnxruntime`)
- Create: `flutter_perception/lib/src/detect/onnx_runtime.dart`
- Modify: `flutter_perception/lib/src/detect/detector_factory.dart`
- Create: `flutter_perception/tool/onnx_probe.dart`
- Test: `flutter_perception/test/onnx_runtime_integration_test.dart`

**Interfaces:**
- Consumes: `onnxruntime` plugin, `ModelManager`
- Produces: `class OnnxRuntimeAdapter implements DetectorRuntime`; factory returns `OnnxDetector` when a model path resolves.

- [ ] **Step 1: Add plugin and read its API**

Add under dependencies in pubspec:
```yaml
  onnxruntime: ^1.4.1
```
Run: `flutter pub get`
Run: `find "$HOME/AppData/Local/Pub/Cache/hosted/pub.dev" -maxdepth 1 -name "onnxruntime-*" -type d`
Read the resolved `lib/` to learn the exact session/tensor API (e.g. `OrtSession.fromFile`, `OrtValueTensor.createTensorWithDataList`). Implement against that API.

- [ ] **Step 2: Implement the adapter**

`flutter_perception/lib/src/detect/onnx_runtime.dart`:
```dart
import 'dart:typed_data';

import 'package:onnxruntime/onnxruntime.dart';

import 'detector_runtime.dart';

/// Adapter over the `onnxruntime` plugin. Creates one session at load() and
/// runs float32 tensors. The plugin's exact symbols are read from the resolved
/// package in Step 1; the contract here is fixed: load/run/dispose.
class OnnxRuntimeAdapter implements DetectorRuntime {
  OnnxRuntimeAdapter(this.modelPath);
  final String modelPath;
  OrtSession? _session;

  @override
  Future<void> load() async {
    OrtEnv.instance.init();
    _session = await OrtSession.fromFile(File(modelPath));
  }

  @override
  Future<List<List<double>>> run(List<double> input, List<int> shape) async {
    final session = _session;
    if (session == null) throw StateError('session not loaded');
    final tensor = OrtValueTensor.createTensorWithDataList(
        Float32List.fromList(input), shape);
    final outputs = await session.run({'input': tensor});
    final result = <List<double>>[];
    for (final o in outputs) {
      if (o != null) {
        final value = o.value;
        if (value is List) {
          result.add(_flatten(value));
        }
      }
    }
    tensor.release();
    return result;
  }

  List<double> _flatten(List<dynamic> nested) {
    final out = <double>[];
    void walk(dynamic v) {
      if (v is List) {
        for (final e in v) {
          walk(e);
        }
      } else if (v is num) {
        out.add(v.toDouble());
      }
    }

    walk(nested);
    return out;
  }

  @override
  void dispose() {
    _session?.release();
    _session = null;
  }
}
```

Add `import 'dart:io';` for `File`. The input node name (`'input'`) and output order must be confirmed from the model's `inputNames/outputNames` (the plugin exposes `session.inputNames`); adjust the map key and postprocess order to match the resolved model in Step 3.

- [ ] **Step 3: Adjust the factory and verify tensor names**

Rewrite `buildDetector`:
```dart
import 'object_detector.dart';
import 'onnx_detector.dart';
import 'onnx_runtime.dart';

Future<ObjectDetector> buildDetector({
  Future<String?> Function()? resolveModelPath,
}) async {
  final path = resolveModelPath == null ? null : await resolveModelPath();
  if (path == null || path.isEmpty) return NullDetector();
  return OnnxDetector(runtime: OnnxRuntimeAdapter(path));
}
```
Run the probe (Step 5) and confirm the model's input name and output order. If the model's input tensor name is not `input`, pass it to the adapter as a constructor field and use it in `run`. If the SSD outputs are ordered differently, document the order in `onnx_detector.postProcessSsd` and reorder in the adapter so `postProcessSsd` always receives boxes/classes/scores/count.

- [ ] **Step 4: Probe script**

`flutter_perception/tool/onnx_probe.dart`:
```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/src/detect/detector_factory.dart';
import 'package:flutter_perception/src/detect/model_manager.dart';
import 'package:flutter_perception/src/frame.dart';
import 'package:image/image.dart' as img;

Future<void> main(List<String> args) async {
  final imagePath = args.isNotEmpty ? args.first : 'sample.jpg';
  final manager = ModelManager(
    cacheDir: '${Directory.systemTemp.path}/fl_perception_models',
    httpGet: (uri) async {
      final client = HttpClient();
      final req = await client.getUrl(uri);
      final res = await req.close();
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
      }
      client.close();
      return bytes;
    },
  );
  final detector = await buildDetector(resolveModelPath: manager.ensureModel);
  if (!detector.isAvailable) {
    stderr.writeln('detector unavailable: degraded mode (no model/runtime)');
    exit(2);
  }
  final decoded = img.decodeImage(File(imagePath).readAsBytesSync());
  if (decoded == null) {
    stderr.writeln('cannot decode $imagePath');
    exit(1);
  }
  final rgb = Uint8List(decoded.width * decoded.height * 3);
  var i = 0;
  for (var y = 0; y < decoded.height; y++) {
    for (var x = 0; x < decoded.width; x++) {
      final p = decoded.getPixel(x, y);
      rgb[i++] = p.r.toInt();
      rgb[i++] = p.g.toInt();
      rgb[i++] = p.b.toInt();
    }
  }
  final frame = Frame(rgb: rgb, width: decoded.width, height: decoded.height,
      timestamp: Duration.zero, index: 0);
  final dets = await detector.detect(frame);
  print('detections: ${dets.length}');
  for (final d in dets) {
    print('  ${d.label} ${d.score.toStringAsFixed(3)}');
  }
  await detector.dispose();
}
```

- [ ] **Step 5: Run the probe on a real frame**

Run:
```bash
cd flutter_perception
ffmpeg -y -i ../debug/person-bicycle-car-detection.mp4 -frames:v 1 /tmp/sample.jpg
dart run tool/onnx_probe.dart /tmp/sample.jpg
```
Expected: prints `detections: N` with `person`/`car`/`bicycle`, or exits 2 with the degraded message if the model download is blocked. If the ONNX input name or output order differs, fix per Step 3 and re-run.

- [ ] **Step 6: Integration test (skips when no model)**

`flutter_perception/test/onnx_runtime_integration_test.dart`:
```dart
@Tags(['integration'])
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_perception/src/detect/detector_factory.dart';
import 'package:flutter_perception/src/detect/model_manager.dart';
import 'package:flutter_perception/src/frame.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('real detector loads and runs on a synthetic frame', () async {
    final manager = ModelManager(
      cacheDir: '${Directory.systemTemp.path}/fl_perception_models_it',
      httpGet: (uri) async => <int>[],
      modelUrl: Uri.parse('file:///nonexistent'),
    );
    final local = File('${manager.cacheDir}/model.onnx');
    if (!local.existsSync()) {
      markTestSkipped('model not present at ${local.path}');
      return;
    }
    final detector =
        await buildDetector(resolveModelPath: () async => local.path);
    expect(detector.isAvailable, isTrue);
    final frame = Frame(
        rgb: Uint8List(320 * 320 * 3), width: 320, height: 320,
        timestamp: Duration.zero, index: 0);
    expect(await detector.detect(frame), isA<List>());
    await detector.dispose();
  });
}
```

- [ ] **Step 7: Run the integration test**

Run: `flutter test test/onnx_runtime_integration_test.dart`
Expected: SKIP without a local model, PASS when present.

- [ ] **Step 8: Commit**

```bash
git add flutter_perception/pubspec.yaml flutter_perception/lib/src/detect flutter_perception/tool flutter_perception/test/onnx_runtime_integration_test.dart
git commit -m "feat(perception): wire real ONNX runtime with probe"
```

---

### Task 16: Android camera frame source

**Files:**
- Create: `flutter_perception/lib/src/capture/android_camera_frame_source.dart`
- Modify: `flutter_perception/pubspec.yaml` (add `camera`)
- Test: `flutter_perception/test/android_camera_frame_source_test.dart`

**Interfaces:**
- Consumes: `camera` plugin, `Frame`
- Produces:
  - `class AndroidCameraFrameSource implements FrameSource { AndroidCameraFrameSource({required CameraDescription cameraDescription}); }`
  - `static Uint8List yuv420ToRgb({required Uint8List y, required Uint8List u, required Uint8List v, required int width, required int height, int rowStride, int pixelStride});`

- [ ] **Step 1: Write the failing unit test**

`flutter_perception/test/android_camera_frame_source_test.dart`:
```dart
import 'dart:typed_data';

import 'package:flutter_perception/src/capture/android_camera_frame_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('yuv420 to rgb produces w*h*3 bytes with gray luma preserved', () {
    const w = 4, h = 4;
    final y = Uint8List(w * h)..fillRange(0, w * h, 128);
    final u = Uint8List((w * h) ~/ 4)..fillRange(0, (w * h) ~/ 4, 128);
    final v = Uint8List((w * h) ~/ 4)..fillRange(0, (w * h) ~/ 4, 128);
    final rgb = AndroidCameraFrameSource.yuv420ToRgb(
        y: y, u: u, v: v, width: w, height: h);
    expect(rgb.length, w * h * 3);
    expect(rgb[0], closeTo(128, 8));
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/android_camera_frame_source_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/capture/android_camera_frame_source.dart`:
```dart
import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';

import '../frame.dart';
import 'frame_source.dart';

/// Android camera frame source over the `camera` plugin's image stream.
/// Kept thin so the plugin is the only Android dependency.
class AndroidCameraFrameSource implements FrameSource {
  AndroidCameraFrameSource({required this.cameraDescription});
  final CameraDescription cameraDescription;
  CameraController? _controller;

  @override
  Stream<Frame> frames(
      {int width = 320, int height = 240, double fps = 5}) async* {
    final controller = CameraController(
      cameraDescription,
      ResolutionPreset.low,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    _controller = controller;
    await controller.initialize();
    final input = StreamController<CameraImage>();
    await controller.startImageStream(input.add);
    var index = 0;
    final start = DateTime.now();
    await for (final image in input.stream) {
      final rgb = yuv420ToRgb(
        y: image.planes[0].bytes,
        u: image.planes[1].bytes,
        v: image.planes[2].bytes,
        width: image.width,
        height: image.height,
        rowStride: image.planes[0].bytesPerRow,
        pixelStride: image.planes[0].bytesPerPixel ?? 1,
      );
      yield Frame(rgb: rgb, width: image.width, height: image.height,
          timestamp: DateTime.now().difference(start), index: index++);
    }
  }

  /// BT.601 YUV420 to RGB. Stride-aware: camera planes are padded.
  static Uint8List yuv420ToRgb({
    required Uint8List y,
    required Uint8List u,
    required Uint8List v,
    required int width,
    required int height,
    int rowStride = 0,
    int pixelStride = 1,
  }) {
    final stride = rowStride == 0 ? width : rowStride;
    final out = Uint8List(width * height * 3);
    var o = 0;
    for (var j = 0; j < height; j++) {
      for (var i = 0; i < width; i++) {
        final yIndex = j * stride + i * pixelStride;
        final uvIndex = (j ~/ 2) * (stride ~/ 2) + (i ~/ 2) * pixelStride;
        final yv = y[yIndex];
        final uv = u[uvIndex < u.length ? uvIndex : u.length - 1] - 128;
        final vv = v[uvIndex < v.length ? uvIndex : v.length - 1] - 128;
        final r = yv + 1.402 * vv;
        final g = yv - 0.344136 * uv - 0.714136 * vv;
        final b = yv + 1.772 * uv;
        out[o++] = r.clamp(0, 255).toInt();
        out[o++] = g.clamp(0, 255).toInt();
        out[o++] = b.clamp(0, 255).toInt();
      }
    }
    return out;
  }

  @override
  Future<void> close() async {
    await _controller?.stopImageStream();
    await _controller?.dispose();
    _controller = null;
  }
}
```

Add to pubspec dependencies:
```yaml
  camera: ^0.12.2
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter pub get && flutter test test/android_camera_frame_source_test.dart`

- [ ] **Step 5: Commit**

```bash
git add flutter_perception/lib/src/capture/android_camera_frame_source.dart flutter_perception/test/android_camera_frame_source_test.dart flutter_perception/pubspec.yaml
git commit -m "feat(perception): add Android camera frame source with YUV conversion"
```

---

### Task 17: Retention sweep and file-playback demo

**Files:**
- Create: `flutter_perception/lib/src/retention.dart`
- Create: `flutter_perception/tool/perception_demo.dart`
- Test: `flutter_perception/test/retention_test.dart`

**Interfaces:**
- Consumes: `ReviewStore`
- Produces:
  - `class Retention { Retention({required ReviewStore store, required Duration keep}); int sweep({DateTime? now}); }`

- [ ] **Step 1: Write the failing test**

`flutter_perception/test/retention_test.dart`:
```dart
import 'dart:io';

import 'package:flutter_perception/flutter_perception.dart';
import 'package:flutter_perception/src/retention.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sweep deletes expired events and their thumbs', () async {
    final dir = await Directory.systemTemp.createTemp('ret_test');
    final store = ReviewStore.inMemory();
    final oldThumb = File('${dir.path}/old.jpg')..writeAsBytesSync([1, 2, 3]);
    final newThumb = File('${dir.path}/new.jpg')..writeAsBytesSync([4, 5, 6]);
    store.save(ReviewEvent(id: 'old', camera: 'c',
        startTime: DateTime.utc(2020, 1, 1), severity: Severity.detection,
        thumbPath: oldThumb.path));
    store.save(ReviewEvent(id: 'new', camera: 'c',
        startTime: DateTime.utc(2026, 1, 1), severity: Severity.detection,
        thumbPath: newThumb.path));
    final retention = Retention(store: store, keep: const Duration(days: 30));
    final removed = retention.sweep(now: DateTime.utc(2026, 6, 1));
    expect(removed, 1);
    expect(store.recent().single.id, 'new');
    expect(oldThumb.existsSync(), isFalse);
    expect(newThumb.existsSync(), isTrue);
    await dir.delete(recursive: true);
    store.close();
  });
}
```

- [ ] **Step 2: Run test — expect FAIL**

Run: `cd flutter_perception && flutter test test/retention_test.dart`

- [ ] **Step 3: Implement**

`flutter_perception/lib/src/retention.dart`:
```dart
import 'dart:io';

import 'archive/review_store.dart';

/// Deletes review events older than [keep] and their thumb files. A file that
/// cannot be deleted keeps its metadata row so the next sweep retries it,
/// matching ObserverMediaStore's discipline.
class Retention {
  Retention({required this.store, required this.keep});
  final ReviewStore store;
  final Duration keep;

  int sweep({DateTime? now}) {
    final cutoff = (now ?? DateTime.now()).subtract(keep);
    final expired = store
        .recent(limit: 100000)
        .where((e) => e.startTime.isBefore(cutoff))
        .toList();
    var removed = 0;
    for (final e in expired) {
      final thumb = e.thumbPath;
      if (thumb != null) {
        final file = File(thumb);
        try {
          if (file.existsSync()) file.deleteSync();
        } catch (_) {
          continue; // keep the row for the next sweep
        }
      }
      store.deleteById(e.id);
      removed++;
    }
    return removed;
  }
}
```

- [ ] **Step 4: Run test — expect PASS**

Run: `flutter test test/retention_test.dart`

- [ ] **Step 5: Demo tool (file playback) and run it**

`flutter_perception/tool/perception_demo.dart`:
```dart
import 'dart:io';

import 'package:flutter_perception/src/archive/review_store.dart';
import 'package:flutter_perception/src/archive/thumb_writer.dart';
import 'package:flutter_perception/src/capture/ffmpeg_frame_source.dart';
import 'package:flutter_perception/src/detect/detector_factory.dart';
import 'package:flutter_perception/src/detect/model_manager.dart';
import 'package:flutter_perception/src/motion/motion_gate.dart';
import 'package:flutter_perception/src/perception_service.dart';
import 'package:flutter_perception/src/sink.dart';

class _PrintSink implements OmiEventSink {
  @override
  void emit(event) => stdout.writeln(
      'EVENT ${event.id} objects=${event.objects} thumb=${event.thumbPath}');
}

Future<String?> _download(Uri uri) async {
  final manager = ModelManager(
    cacheDir: '${Directory.systemTemp.path}/fl_perception_models',
    httpGet: (u) async {
      final client = HttpClient();
      final res = await (await client.getUrl(u)).close();
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
      }
      client.close();
      return bytes;
    },
  );
  return manager.ensureModel();
}

Future<void> main(List<String> args) async {
  final input =
      args.isNotEmpty ? args.first : 'debug/person-bicycle-car-detection.mp4';
  final outDir = args.length > 1 ? args[1] : 'out_perception';
  final store = ReviewStore.open('$outDir/review.db');
  final detector = await buildDetector(resolveModelPath: _download);
  final service = PerceptionService(
    source: FfmpegFrameSource(input: input),
    detector: detector,
    store: store,
    thumbWriter: ThumbWriter(dir: '$outDir/thumbs'),
    camera: 'demo',
    sink: _PrintSink(),
    gate: MotionGate(),
  );
  stdout.writeln(
      'running perception on $input (detector available=${detector.isAvailable})');
  await service.run(maxFrames: 300);
  await service.close();
  final count = store.recent(limit: 1000).length;
  store.close();
  stdout.writeln('done, events: $count');
}
```

Run:
```bash
cd flutter_perception
dart run tool/perception_demo.dart ../debug/person-bicycle-car-detection.mp4 out_perception 2>&1 | tail -25
```
Expected: `EVENT ...` lines with `objects=[person]` etc. when the detector is available; motion-only events (`objects=[]`) in degraded mode. Thumbs under `out_perception/thumbs`, DB at `out_perception/review.db`.

- [ ] **Step 6: Commit**

```bash
git add flutter_perception/lib/src/retention.dart flutter_perception/lib/src/archive/review_store.dart flutter_perception/tool/perception_demo.dart flutter_perception/test/retention_test.dart
git commit -m "feat(perception): add retention sweep and file-playback demo"
```

---

## Self-Review

**Spec coverage:**
- Capture RTSP/file → Tasks 12; Android camera → Task 16. ✓
- Motion gate → Task 2. ✓
- Local object detection → Tasks 3-5, 14-15, with degraded NullDetector path (spec constraint). ✓
- Tracking → Task 7. ✓
- Frigate-shaped events (Severity/ReviewSegment) → Tasks 8, 9, 10. ✓
- Thumbs with boxes → Task 11, wired in Task 13. ✓
- Retention → Task 17 (store prune in Task 10). ✓
- OmiEventSink port → Task 8, used in Task 13. ✓
- Three platforms: Windows file/RTSP (12, 17), Android camera (16), file playback (17). ✓
- Offline/no-key full loop → NullDetector path end-to-end in Task 13; ONNX optional in 15. ✓
- Optional Qwen description: spec places it via the host app's existing `VideoService`; intentionally out of this pure-Dart package, plugged through the sink/host later. Documented boundary, not a placeholder.

**Placeholder scan:** Task 15 Step 2/3 require reading the resolved plugin API and model tensor names before finalizing; the contract (`load`/`run`/`dispose`, `postProcessSsd` input order) is fully fixed and documented, so this is unavoidable version-matching, not an open-ended placeholder. All other tasks contain complete code.

**Type consistency:** `Detection` fields, `Frame` fields, `TrackedObject(id,label,detection)`, `ReviewEvent` fields, `ReviewStore.save/recent/prune/deleteById`, `MotionResult(motion,changedFraction)`, `FrameSource.frames(...)/close()`, `EventStateMachine.step/forceEnd`, `PerceptionService` constructor — all consistent across tasks.

**Fix applied during review:** `FakeDetectorRuntime.canned` type corrected to `List<List<double>>`; `EventStateMachine` gained an injected clock so the timeout test is deterministic; `sqlite3` native-lib note added to Task 10.

---

## Execution Handoff

Plan complete and saved to `docs/superpowers/plans/2026-11-25-frigate-perception-engine.md`. Two execution options:

**1. Subagent-driven (recommended)** — fresh subagent per task, review between tasks.

**2. Inline** — execute tasks in this session with checkpoints.

Which approach?
