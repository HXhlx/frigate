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
