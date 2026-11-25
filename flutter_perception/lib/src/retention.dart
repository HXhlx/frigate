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
