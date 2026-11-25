import 'package:flutter_perception/src/detect/detection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LabelMap resolves known ids and rejects out of range', () {
    final map = LabelMap(kCocoLabels);
    expect(map.labelFor(1), 'person');
    expect(map.labelFor(18), 'dog');
    expect(map.labelFor(38), 'kite');
    expect(map.labelFor(90), 'hair brush');
    expect(map.labelFor(0), isNull); // background in 1-based TF ids
    expect(map.labelFor(-1), isNull);
    expect(map.labelFor(91), isNull);
    expect(map.labelFor(9999), isNull);
  });

  test('Detection is immutable value', () {
    const d = Detection(label: 'car', score: 0.9,
        ymin: 0.1, xmin: 0.1, ymax: 0.5, xmax: 0.5);
    expect(d.label, 'car');
    expect(d.width, closeTo(0.4, 1e-9));
  });
}
