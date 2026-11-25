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

  test('roundtrip preserves UTC timestamps', () {
    final store = ReviewStore.inMemory();
    final start = DateTime.utc(2026, 1, 1);
    final end = DateTime.utc(2026, 1, 1, 0, 0, 10);
    store.save(ReviewEvent(
        id: 'rt', camera: 'front', startTime: start, endTime: end,
        severity: Severity.detection, objects: const ['person']));
    final row = store.recent().single;
    expect(row.startTime, start);
    expect(row.endTime, end);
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

  test('expiredBefore returns only rows before the cutoff, oldest first', () {
    final store = ReviewStore.inMemory();
    store.save(_e('new', DateTime.utc(2026, 6, 2)));
    store.save(_e('old_b', DateTime.utc(2026, 1, 2)));
    store.save(_e('old_a', DateTime.utc(2026, 1, 1)));
    final rows = store.expiredBefore(DateTime.utc(2026, 6, 1));
    expect(rows.map((e) => e.id).toList(), ['old_a', 'old_b']);
    store.close();
  });

  test('save accepts a null thumb path and roundtrips it', () {
    final store = ReviewStore.inMemory();
    store.save(_e('nothumb', DateTime.utc(2026, 1, 1)));
    expect(store.recent().single.thumbPath, isNull);
    store.close();
  });
}
