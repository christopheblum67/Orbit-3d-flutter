import 'dart:async';

import 'package:flutter/widgets.dart';

/// Nombre de lettres à partir duquel la recherche d'un catalogue filtre la
/// grille et propose des titres. En dessous, une requête ne cible rien
/// (des dizaines de milliers de titres contiennent « ch ») et coûterait une
/// lecture de base inutile à chaque frappe.
const int kCatalogSearchMinLetters = 3;

/// Nombre maximal de titres proposés sous le champ.
const int kCatalogSearchMaxSuggestions = 6;

final RegExp _languageTag = RegExp(r'^\s*[|\[(]\s*[A-Za-z]{2,3}\s*[|\])]\s*');
final RegExp _wordSeparators = RegExp(r'[\s\-:.,;!?()\[\]|/]+');

/// Titre sans l'étiquette de langue des panels IPTV (« |FR| Chat noir »).
String cleanSuggestionTitle(String title) =>
    title.replaceFirst(_languageTag, '').trim();

/// Titres proposés pour [query] : sans étiquette de langue, sans doublon
/// (un même film existe souvent en plusieurs langues), ceux qui commencent par
/// la saisie d'abord, puis ceux dont un mot commence ainsi, puis les autres.
/// Un titre qui ne correspond que par son genre n'est pas proposé.
List<String> rankSuggestionTitles(
  Iterable<String> titles,
  String query, {
  int max = kCatalogSearchMaxSuggestions,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final seen = <String>{};
  final ranked = <({int score, int order, String title})>[];
  var order = 0;
  for (final raw in titles) {
    final title = cleanSuggestionTitle(raw);
    final lower = title.toLowerCase();
    if (title.isEmpty || !seen.add(lower)) continue;
    final int score;
    if (lower.startsWith(q)) {
      score = 0;
    } else if (lower.split(_wordSeparators).any((w) => w.startsWith(q))) {
      score = 1;
    } else if (lower.contains(q)) {
      score = 2;
    } else {
      continue;
    }
    ranked.add((score: score, order: order++, title: title));
  }
  ranked.sort((a, b) {
    final byScore = a.score.compareTo(b.score);
    return byScore != 0 ? byScore : a.order.compareTo(b.order);
  });
  return [for (final r in ranked.take(max)) r.title];
}

/// État de la recherche d'un écran Films / Séries : texte saisi, requête
/// appliquée au catalogue, titres proposés, et remise à zéro des mots-clés.
///
/// - La grille n'est filtrée qu'à partir de [kCatalogSearchMinLetters] lettres
///   (ou dès la validation du clavier), après [applyDelay] de pause de frappe.
/// - Les titres proposés sont chargés par [fetchSuggestions] à partir du même
///   seuil ; ils restent affichés pendant la saisie et tant que le focus est
///   dans la liste.
class CatalogSearchController extends ChangeNotifier {
  CatalogSearchController({
    required this.fetchSuggestions,
    this.applyDelay = const Duration(milliseconds: 200),
    this.suggestDelay = const Duration(milliseconds: 150),
    this.editGrace = const Duration(milliseconds: 300),
  });

  /// Titres candidats pour une saisie d'au moins [kCatalogSearchMinLetters]
  /// lettres (le classement et le dédoublonnage sont faits ici).
  final Future<List<String>> Function(String query) fetchSuggestions;
  final Duration applyDelay;
  final Duration suggestDelay;

  /// Délai pendant lequel la liste reste affichée après la fin de la saisie :
  /// le temps que le focus passe du champ à la liste.
  final Duration editGrace;

  final TextEditingController text = TextEditingController();

  /// Focus de la première proposition : la flèche bas du champ y mène.
  final FocusNode firstSuggestionFocus =
      FocusNode(debugLabel: 'CatalogSearchFirstSuggestion');

  String _applied = '';
  List<String> _suggestions = const [];
  bool _editing = false;
  bool _panelFocused = false;
  bool _grace = false;
  bool _disposed = false;
  int _generation = 0;
  Timer? _applyTimer;
  Timer? _suggestTimer;
  Timer? _graceTimer;

  /// Requête réellement appliquée au catalogue.
  String get applied => _applied;

  bool get hasText => text.text.trim().isNotEmpty;

  List<String> get suggestions => _suggestions;

  bool get suggestionsVisible =>
      _suggestions.isNotEmpty && (_editing || _panelFocused || _grace);

  /// Saisie modifiée (champ de recherche ou effacement).
  void onChanged(String value) {
    final q = value.trim();
    _cancelPending();
    final generation = ++_generation;
    if (q.length < kCatalogSearchMinLetters) {
      _applyQuery('');
      _setSuggestions(const []);
      return;
    }
    _applyTimer = Timer(applyDelay, () => _applyQuery(q));
    _suggestTimer = Timer(suggestDelay, () async {
      List<String> found;
      try {
        found = await fetchSuggestions(q);
      } catch (_) {
        found = const [];
      }
      if (_disposed || generation != _generation) return;
      _setSuggestions(rankSuggestionTitles(found, q));
    });
  }

  /// Validation du clavier : la saisie est appliquée telle quelle, même courte.
  void submit() {
    _cancelPending();
    _generation++;
    _applyQuery(text.text.trim());
    _setSuggestions(const []);
  }

  /// Titre choisi dans la liste : il remplace la saisie et filtre la grille.
  void applySuggestion(String title) {
    _cancelPending();
    _generation++;
    text.value = TextEditingValue(
      text: title,
      selection: TextSelection.collapsed(offset: title.length),
    );
    _applyQuery(title);
    _setSuggestions(const []);
  }

  /// Retire les mots-clés : champ, filtre de la grille et propositions.
  void clear() {
    _cancelPending();
    _generation++;
    if (text.text.isNotEmpty) text.clear();
    _applyQuery('');
    _setSuggestions(const []);
  }

  /// Le champ entre ou sort du mode saisie.
  void setEditing(bool editing) {
    if (_editing == editing) return;
    _editing = editing;
    _graceTimer?.cancel();
    if (editing) {
      _grace = false;
    } else {
      _grace = true;
      _graceTimer = Timer(editGrace, () {
        _grace = false;
        _notify();
      });
    }
    _notify();
  }

  /// Le focus est entré dans (ou sorti de) la liste des propositions.
  void setPanelFocused(bool focused) {
    if (_panelFocused == focused) return;
    _panelFocused = focused;
    _notify();
  }

  /// Donne le focus à la première proposition ; faux s'il n'y en a pas.
  bool focusSuggestions() {
    if (!suggestionsVisible || firstSuggestionFocus.context == null) {
      return false;
    }
    firstSuggestionFocus.requestFocus();
    return true;
  }

  void _cancelPending() {
    _applyTimer?.cancel();
    _suggestTimer?.cancel();
  }

  void _applyQuery(String query) {
    if (_applied == query) return;
    _applied = query;
    _notify();
  }

  void _setSuggestions(List<String> suggestions) {
    if (suggestions.isEmpty) _panelFocused = false;
    if (_suggestions.length == suggestions.length &&
        _suggestions.indexed.every((e) => e.$2 == suggestions[e.$1])) {
      return;
    }
    _suggestions = suggestions;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _applyTimer?.cancel();
    _suggestTimer?.cancel();
    _graceTimer?.cancel();
    text.dispose();
    firstSuggestionFocus.dispose();
    super.dispose();
  }
}
