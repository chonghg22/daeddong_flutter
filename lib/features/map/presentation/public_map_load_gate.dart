/// Invalidates public map fetches queued before a personal map flow.
class PublicMapLoadGate {
  bool _paused = false;
  int _generation = 0;

  int? get ticket => _paused ? null : _generation;

  bool allows(int? ticket) => ticket != null && ticket == this.ticket;

  bool pause() {
    if (_paused) return false;
    _paused = true;
    _generation++;
    return true;
  }

  void resume() {
    _paused = false;
  }
}
