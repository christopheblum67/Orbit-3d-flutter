import 'dart:async';
import 'dart:collection';

/// Déclenche un préchauffage quand un élément reste sélectionné assez
/// longtemps, sans jamais enchaîner les requêtes.
///
/// Parcourir une grille à la télécommande fait défiler le focus : seul un
/// élément qui garde le focus [dwell] est réchauffé, au plus un à la fois, et
/// au plus un toutes les [minGap]. Un élément déjà réchauffé ne l'est pas deux
/// fois (comparaison par identité, les modèles n'ont pas d'égalité par valeur).
class FocusDwellWarmer<T extends Object> {
  FocusDwellWarmer({
    required this.warm,
    this.dwell = const Duration(seconds: 1),
    this.minGap = const Duration(seconds: 3),
    this.maxRemembered = 200,
  });

  final Future<void> Function(T item) warm;
  final Duration dwell;
  final Duration minGap;
  final int maxRemembered;

  final Set<T> _done = HashSet<T>.identity();
  T? _candidate;
  Timer? _dwellTimer;
  Timer? _gapTimer;
  bool _ready = false;
  bool _busy = false;
  bool _disposed = false;

  /// À appeler quand [item] prend ([focused] = true) ou perd le focus.
  void focusChanged(T item, bool focused) {
    if (_disposed) return;
    if (focused) {
      _candidate = item;
      _ready = false;
      _dwellTimer?.cancel();
      _dwellTimer = Timer(dwell, () {
        _ready = true;
        _tryRun();
      });
    } else if (identical(_candidate, item)) {
      _candidate = null;
      _ready = false;
      _dwellTimer?.cancel();
    }
  }

  void _tryRun() {
    final item = _candidate;
    if (_disposed ||
        !_ready ||
        _busy ||
        (_gapTimer?.isActive ?? false) ||
        item == null) {
      return;
    }
    _ready = false;
    if (_done.contains(item)) return;
    if (_done.length >= maxRemembered) _done.clear();
    _done.add(item);
    _busy = true;
    _gapTimer = Timer(minGap, _tryRun);
    () async {
      try {
        await warm(item);
      } catch (_) {
        // Optimisation opportuniste : l'écran de détail recharge de toute façon.
      } finally {
        _busy = false;
        _tryRun();
      }
    }();
  }

  void dispose() {
    _disposed = true;
    _dwellTimer?.cancel();
    _gapTimer?.cancel();
    _candidate = null;
  }
}
