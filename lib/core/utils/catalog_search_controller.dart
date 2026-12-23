import 'dart:async';

import 'package:flutter/widgets.dart';

/// Nombre de lettres à partir duquel la recherche d'un catalogue filtre la
/// grille et propose des titres. En dessous, une requête ne cible rien
/// (des dizaines de milliers de titres contiennent « ch ») et coûterait une
/// lecture inutile à chaque frappe.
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
/// - Les titres proposés sont dérivés par l'écran des premiers résultats de la
///   grille ([setSuggestions]) : aucune requête de plus. Ils restent affichés
///   pendant la saisie et tant que le focus est dans la liste.
class CatalogSearchController extends ChangeNotifier {
  CatalogSearchController({
    this.applyDelay = const Duration(milliseconds: 200),
    this.editGrace = const Duration(milliseconds: 300),
  });

  final Duration applyDelay;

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

  /// Vrai après le choix d'un titre ou une validation : la liste ne revient
  /// qu'à la saisie suivante.
  bool _suppressed = false;
  Timer? _applyTimer;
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
    _applyTimer?.cancel();
    _suppressed = false;
    if (q.length < kCatalogSearchMinLetters) {
      _applyQuery('');
      return;
    }
    _applyTimer = Timer(applyDelay, () => _applyQuery(q));
  }

  /// Validation du clavier : la saisie est appliquée telle quelle, même courte.
  void submit() {
    _applyTimer?.cancel();
    _suppressed = true;
    _applyQuery(text.text.trim());
    _setSuggestions(const []);
  }

  /// Titre choisi dans la liste : il remplace la saisie et filtre la grille.
  void applySuggestion(String title) {
    _applyTimer?.cancel();
    _suppressed = true;
    text.value = TextEditingValue(
      text: title,
      selection: TextSelection.collapsed(offset: title.length),
    );
    _applyQuery(title);
    _setSuggestions(const []);
  }

  /// Retire les mots-clés : champ, filtre de la grille et propositions.
  void clear() {
    _applyTimer?.cancel();
    _suppressed = false;
    if (text.text.isNotEmpty) text.clear();
    _applyQuery('');
    _setSuggestions(const []);
  }

  /// Titres proposés pour la requête appliquée (premiers résultats de la
  /// grille). Sans effet si plus aucune requête n'est appliquée, ou juste
  /// après le choix d'un titre.
  void setSuggestions(List<String> suggestions) {
    if (_applied.isEmpty || _suppressed) return;
    _setSuggestions(suggestions);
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

  void _applyQuery(String query) {
    if (_applied == query) return;
    _applied = query;
    // Sans requête, plus de propositions ; sinon les précédentes restent
    // affichées jusqu'à l'arrivée des premiers résultats de la nouvelle.
    if (query.isEmpty) _setSuggestions(const []);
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
    _graceTimer?.cancel();
    text.dispose();
    firstSuggestionFocus.dispose();
    super.dispose();
  }
}
