import 'package:flutter_perception/src/detect/onnx_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('orderSsdOutputs maps named outputs to boxes/classes/scores/count',
      () {
    final ordered = OnnxRuntimeAdapter.orderSsdOutputs({
      'detection_scores': [0.9, 0.8],
      'num_detections': [2.0],
      'detection_boxes': [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8],
      'detection_classes': [1.0, 3.0],
    });
    expect(ordered.length, 4);
    expect(ordered[0], [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8]);
    expect(ordered[1], [1.0, 3.0]);
    expect(ordered[2], [0.9, 0.8]);
    expect(ordered[3], [2.0]);
  });

  test('orderSsdOutputs keeps raw order when names are unknown', () {
    final raw = <String, List<double>>{
      'output_0': [1.0],
      'output_1': [2.0],
    };
    expect(OnnxRuntimeAdapter.orderSsdOutputs(raw), [raw['output_0'], raw['output_1']]);
  });

  test('orderSsdOutputs handles TF-style names with :0 suffix', () {
    final ordered = OnnxRuntimeAdapter.orderSsdOutputs({
      'detection_classes:0': [1.0],
      'detection_boxes:0': [0.1, 0.2, 0.3, 0.4],
      'num_detections:0': [1.0],
      'detection_scores:0': [0.75],
    });
    expect(ordered.length, 4);
    expect(ordered[0], [0.1, 0.2, 0.3, 0.4]);
    expect(ordered[1], [1.0]);
    expect(ordered[2], [0.75]);
    expect(ordered[3], [1.0]);
  });
}
