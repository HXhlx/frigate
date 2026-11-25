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
    // Wire epoch seconds are UTC (frigate convention); parse as UTC so
    // roundtrips preserve the input's isUtc flag.
    DateTime fromSecs(double? s) => DateTime.fromMillisecondsSinceEpoch(
        ((s ?? 0) * 1000).round(),
        isUtc: true);
    final start = secs(j['start_time']);
    final end = secs(j['end_time']);
    return ReviewEvent(
      id: j['id'] as String,
      camera: j['camera'] as String,
      startTime: fromSecs(start),
      endTime: end == null ? null : fromSecs(end),
      severity: Severity.fromWire(j['severity'] as String? ?? 'detection'),
      objects: (j['objects'] as List?)?.cast<String>() ?? const [],
      description: j['description'] as String?,
      thumbPath: j['thumb_path'] as String?,
    );
  }
}
