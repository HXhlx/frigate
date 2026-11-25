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
