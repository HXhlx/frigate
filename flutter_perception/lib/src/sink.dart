import 'events/review_event.dart';

/// Dart port of omi_frigate_bridge.OmiEventSink: a downstream consumer of
/// finished review events (omi memory, desktop timeline, ...).
abstract class OmiEventSink {
  void emit(ReviewEvent event);
}

/// Default sink that drops events.
class NullSink implements OmiEventSink {
  @override
  void emit(ReviewEvent event) {}
}
