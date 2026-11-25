import 'dart:io';

import 'package:flutter_perception/src/detect/model_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ensureModel downloads once then reuses the cached file', () async {
    final tmp = await Directory.systemTemp.createTemp('mm_test');
    var downloads = 0;
    final mm = ModelManager(
      cacheDir: tmp.path,
      modelUrl: Uri.parse('https://example.test/ssd.onnx'),
      httpGet: (_) async {
        downloads++;
        return List<int>.filled(64, 7);
      },
    );
    final a = await mm.ensureModel();
    expect(a, isNotNull);
    expect(File(a!).existsSync(), isTrue);
    final b = await mm.ensureModel();
    expect(b, a);
    expect(downloads, 1);
    await tmp.delete(recursive: true);
  });

  test('ensureModel returns null when download fails', () async {
    final tmp = await Directory.systemTemp.createTemp('mm_fail');
    final mm = ModelManager(
      cacheDir: tmp.path,
      modelUrl: Uri.parse('https://example.test/x.onnx'),
      httpGet: (_) async => throw const SocketException('offline'),
    );
    expect(await mm.ensureModel(), isNull);
    await tmp.delete(recursive: true);
  });
}
