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
