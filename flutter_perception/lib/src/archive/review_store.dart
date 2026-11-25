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

  /// Rows strictly older than [cutoff], oldest first. Lets Retention sweep
  /// with a single cutoff query instead of paging the whole table through
  /// `recent` and filtering in Dart.
  List<ReviewEvent> expiredBefore(DateTime cutoff) {
    final rows = _db.select(
      'SELECT * FROM review_segment WHERE start_time < ? ORDER BY start_time ASC',
      [cutoff.millisecondsSinceEpoch / 1000.0],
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
        ((r['start_time'] as num) * 1000).round(), isUtc: true),
    endTime: r['end_time'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            ((r['end_time'] as num) * 1000).round(), isUtc: true),
    severity: Severity.fromWire(r['severity'] as String),
    objects: (jsonDecode(r['objects'] as String? ?? '[]') as List).cast<String>(),
    description: r['description'] as String?,
    thumbPath: r['thumb_path'] as String?,
  );
}
