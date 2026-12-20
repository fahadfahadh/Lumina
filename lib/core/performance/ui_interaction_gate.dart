/// Coordinates background work (CLIP indexing, library scanning) with active user gestures
/// so scrolling, tab switching, album changes, and reloads stay buttery smooth.
class UiInteractionGate {
  UiInteractionGate._();
  static final UiInteractionGate instance = UiInteractionGate._();

  bool _isScrolling = false;
  DateTime _lastInteractionAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get isUserScrolling => _isScrolling;

  void setScrolling(bool active) {
    _isScrolling = active;
    if (active) {
      _lastInteractionAt = DateTime.now();
    }
  }

  void notifyInteraction() {
    _lastInteractionAt = DateTime.now();
  }

  bool isBusy({Duration cooldown = const Duration(milliseconds: 320)}) {
    if (_isScrolling) return true;
    return DateTime.now().difference(_lastInteractionAt) < cooldown;
  }

  Future<void> yieldIfBusy({
    Duration cooldown = const Duration(milliseconds: 320),
    Duration pollInterval = const Duration(milliseconds: 80),
  }) async {
    while (isBusy(cooldown: cooldown)) {
      await Future<void>.delayed(pollInterval);
    }
  }
}
