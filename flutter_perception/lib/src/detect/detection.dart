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

/// Class-id to label mapping. TF SSD exports (ssd_mobilenet family) emit
/// 1-based ids over the 90-category COCO label map; id 0 is background.
class LabelMap {
  LabelMap(this._labels);
  final List<String> _labels;

  String? labelFor(int classId) {
    if (classId <= 0 || classId >= _labels.length) return null;
    return _labels[classId];
  }

  int get length => _labels.length;
}

/// Index equals the model's class id; entry 0 is the never-returned
/// background placeholder. Verified against ssd_mobilenet_v1_10.onnx:
/// id 18 = dog, id 1 = person, id 38 = kite.
const List<String> kCocoLabels = <String>[
  '__background__', 'person', 'bicycle', 'car', 'motorcycle', 'airplane',
  'bus', 'train', 'truck', 'boat', 'traffic light', 'fire hydrant',
  'street sign', 'stop sign', 'parking meter', 'bench', 'bird', 'cat', 'dog',
  'horse', 'sheep', 'cow', 'elephant', 'bear', 'zebra', 'giraffe', 'hat',
  'backpack', 'umbrella', 'shoe', 'eye glasses', 'handbag', 'tie',
  'suitcase', 'frisbee', 'skis', 'snowboard', 'sports ball', 'kite',
  'baseball bat', 'baseball glove', 'skateboard', 'surfboard',
  'tennis racket', 'bottle', 'wine glass', 'cup', 'fork', 'knife', 'spoon',
  'bowl', 'banana', 'apple', 'sandwich', 'orange', 'broccoli', 'carrot',
  'hot dog', 'pizza', 'donut', 'cake', 'chair', 'couch', 'potted plant',
  'bed', 'mirror', 'dining table', 'window', 'desk', 'toilet', 'door', 'tv',
  'laptop', 'mouse', 'remote', 'keyboard', 'cell phone', 'microwave',
  'oven', 'toaster', 'sink', 'refrigerator', 'blender', 'book', 'clock',
  'vase', 'scissors', 'teddy bear', 'hair drier', 'toothbrush',
  'hair brush',
];
