import 'dart:io';

import 'package:flutter_perception/flutter_perception.dart';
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
        startTime: DateTime.utc(2026, 5, 15), severity: Severity.detection,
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

  test('sweep removes an expired row a bounded recent() window would miss',
      () {
    // Small-scale stand-in for the 100k-row stall: 'old' sits past
    // recent()'s default 50-row window, so only the cutoff query reaches it.
    final store = ReviewStore.inMemory();
    for (var i = 0; i < 60; i++) {
      store.save(ReviewEvent(id: 'n$i', camera: 'c',
          startTime: DateTime.utc(2026, 7, 15)
              .add(Duration(minutes: i)),
          severity: Severity.detection));
    }
    store.save(ReviewEvent(id: 'old', camera: 'c',
        startTime: DateTime.utc(2020, 1, 1),
        severity: Severity.detection));
    expect(store.recent().map((e) => e.id), isNot(contains('old')));
    final retention = Retention(store: store, keep: const Duration(days: 30));
    expect(retention.sweep(now: DateTime.utc(2026, 8, 1)), 1);
    expect(store.recent(limit: 100).map((e) => e.id), isNot(contains('old')));
    store.close();
  });

  test('sweep deletes expired rows without thumbs', () {
    final store = ReviewStore.inMemory();
    store.save(ReviewEvent(id: 'nothumb', camera: 'c',
        startTime: DateTime.utc(2020, 1, 1),
        severity: Severity.detection));
    final retention = Retention(store: store, keep: const Duration(days: 30));
    expect(retention.sweep(now: DateTime.utc(2026, 6, 1)), 1);
    expect(store.recent(), isEmpty);
    store.close();
  });
}
