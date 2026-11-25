import '../frame.dart';

class SourceException implements Exception {
  const SourceException(this.message);
  final String message;
  @override
  String toString() => 'SourceException($message)';
}

/// A live or file source of decoded RGB frames.
abstract class FrameSource {
  /// Emits frames at approximately [fps]; the stream ends on close or error.
  Stream<Frame> frames({int width = 320, int height = 240, double fps = 5});

  Future<void> close();
}
