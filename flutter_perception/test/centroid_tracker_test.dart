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
