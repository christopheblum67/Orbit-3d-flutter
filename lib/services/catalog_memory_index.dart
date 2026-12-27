import 'dart:typed_data';

import 'package:orbit_3d_flutter/services/catalog_db.dart';

/// Séparateur entre le titre et le genre dans `search_key`.
const String _keySeparator = '\u0001';

/// Copie en mémoire des colonnes de recherche d'un catalogue (≈ 175 octets par
/// titre : ≈ 18 Mo pour les 102 147 films de la TV, PSS +21 Mo mesuré) :
/// filtre, tri et pagination s'y font en quelques ms, là où la lecture de
/// l'index SQLite coûtait 2,6 à 3,4 s par frappe sur la TV (mesuré). Seules les
/// lignes de la page affichée sont ensuite lues dans la base.
///
/// Mêmes règles que la requête SQL (`CatalogDb._where` / `_orderBy`) :
/// catégorie, catégories masquées, contenus masqués, adultes / violents,
/// identifiants imposés, sous-chaîne de la clé de recherche, puis tri avec
/// titre puis identifiant en départage.
class CatalogMemoryIndex {
  CatalogMemoryIndex._({
    required this.revision,
    required List<String> ids,
    required List<String> searchKeys,
    required List<String> categoryIds,
    required Int64List sortAdded,
    required Float64List rating,
    required Int32List year,
    required Int8List adult,
    required Int8List violent,
  })  : _ids = ids,
        _searchKeys = searchKeys,
        _categoryIds = categoryIds,
        _sortAdded = sortAdded,
        _rating = rating,
        _year = year,
        _adult = adult,
        _violent = violent;

  /// Séparateurs de la lecture groupée : caractères de contrôle, absents des
  /// titres et des genres.
  static const String _fieldSeparator = '\u001f';
  static const String _recordSeparator = '\u001e';

  /// Lecture groupée : une ligne par catégorie, dont la colonne `p` concatène
  /// les lignes de la catégorie (champs séparés par `char(31)`, lignes par
  /// `char(30)`).
  ///
  /// Mesuré sur la TV : lire les 102 147 films ligne à ligne (8 colonnes, une
  /// `Map` par ligne à travers le canal de plateforme) prenait **14 s**. Ici
  /// SQLite concatène et le canal ne transporte qu'une ligne par catégorie.
  static const String packedColumns = 'category_id AS c, '
      "group_concat(id || char(31) || search_key || char(31) || sort_added || "
      "char(31) || rating || char(31) || year || char(31) || is_adult || "
      'char(31) || is_violent, char(30)) AS p';

  /// Construit l'index depuis la lecture groupée ([packedColumns]).
  ///
  /// Lève [FormatException] si une ligne n'a pas 7 champs (donnée contenant un
  /// séparateur) : l'appelant retombe alors sur la requête SQL. Cède la main à
  /// l'interface régulièrement : sur une TV d'entrée de gamme, l'analyse de
  /// 100 000 lignes ne doit pas figer l'écran.
  static Future<CatalogMemoryIndex> fromPacked(
    Iterable<Map<String, Object?>> groups, {
    required int revision,
    int yieldEvery = 4000,
  }) async {
    final ids = <String>[];
    final keys = <String>[];
    final categories = <String>[];
    final added = <int>[];
    final rating = <double>[];
    final year = <int>[];
    final adult = <int>[];
    final violent = <int>[];
    var sinceYield = 0;
    for (final group in groups) {
      final category = group['c'] as String;
      final packed = group['p'];
      if (packed is! String || packed.isEmpty) continue;
      for (final record in packed.split(_recordSeparator)) {
        final fields = record.split(_fieldSeparator);
        if (fields.length != 7) {
          throw const FormatException('Lecture groupée invalide');
        }
        ids.add(fields[0]);
        keys.add(fields[1]);
        categories.add(category);
        added.add(int.parse(fields[2]));
        rating.add(double.parse(fields[3]));
        year.add(int.parse(fields[4]));
        adult.add(int.parse(fields[5]));
        violent.add(int.parse(fields[6]));
        if (++sinceYield >= yieldEvery) {
          sinceYield = 0;
          await Future<void>.delayed(Duration.zero);
        }
      }
    }
    return CatalogMemoryIndex._(
      revision: revision,
      ids: ids,
      searchKeys: keys,
      categoryIds: categories,
      sortAdded: Int64List.fromList(added),
      rating: Float64List.fromList(rating),
      year: Int32List.fromList(year),
      adult: Int8List.fromList(adult),
      violent: Int8List.fromList(violent),
    );
  }

  /// Révision de la base à la lecture : l'index est périmé dès qu'elle change.
  final int revision;

  final List<String> _ids;
  final List<String> _searchKeys;
  final List<String> _categoryIds;
  final Int64List _sortAdded;
  final Float64List _rating;
  final Int32List _year;
  final Int8List _adult;
  final Int8List _violent;
  List<String>? _titleKeys;

  int get length => _ids.length;

  List<String> get _titles => _titleKeys ??= [
        for (final key in _searchKeys)
          key.contains(_keySeparator)
              ? key.substring(0, key.indexOf(_keySeparator))
              : key,
      ];

  // Dernier tri calculé : les pages suivantes (curseur) le réutilisent.
  String? _cachedKey;
  List<int>? _cachedSorted;

  static String _setKey(Set<String>? s) =>
      s == null ? '-' : '${s.length}:${Object.hashAllUnordered(s)}';

  List<int> _sortedMatches(CatalogFilter f, CatalogSort sort) {
    final query = f.query.trim().toLowerCase();
    final key = '${sort.name}|${f.categoryId}|$query|${f.hideAdultContent}|'
        '${f.hideViolentContent}|${_setKey(f.hiddenCategories)}|'
        '${_setKey(f.hiddenContentIds)}|${_setKey(f.onlyIds)}';
    if (key == _cachedKey) return _cachedSorted!;
    final category = f.categoryId;
    final hiddenCategories = f.hiddenCategories;
    final hiddenIds = f.hiddenContentIds;
    final only = f.onlyIds;
    final matches = <int>[];
    for (var i = 0; i < _ids.length; i++) {
      if (category.isNotEmpty && _categoryIds[i] != category) continue;
      if (hiddenCategories.isNotEmpty &&
          hiddenCategories.contains(_categoryIds[i])) {
        continue;
      }
      if (f.hideAdultContent && _adult[i] != 0) continue;
      if (f.hideViolentContent && _violent[i] != 0) continue;
      if (hiddenIds.isNotEmpty && hiddenIds.contains(_ids[i])) continue;
      if (only != null && !only.contains(_ids[i])) continue;
      if (query.isNotEmpty && !_searchKeys[i].contains(query)) continue;
      matches.add(i);
    }
    matches.sort((a, b) => _compare(a, b, sort));
    _cachedKey = key;
    return _cachedSorted = matches;
  }

  int _byTitle(int a, int b) {
    final titles = _titles;
    final c = titles[a].compareTo(titles[b]);
    return c != 0 ? c : _ids[a].compareTo(_ids[b]);
  }

  int _compare(int a, int b, CatalogSort sort) {
    int primary;
    switch (sort) {
      case CatalogSort.recentlyAdded:
        primary = _sortAdded[b].compareTo(_sortAdded[a]);
      case CatalogSort.recentlyAddedAsc:
        primary = _sortAdded[a].compareTo(_sortAdded[b]);
      case CatalogSort.title:
        return _byTitle(a, b);
      case CatalogSort.titleDesc:
        final titles = _titles;
        final c = titles[b].compareTo(titles[a]);
        return c != 0 ? c : _ids[a].compareTo(_ids[b]);
      case CatalogSort.rating:
        primary = _rating[b].compareTo(_rating[a]);
      case CatalogSort.ratingAsc:
        primary = _rating[a].compareTo(_rating[b]);
      case CatalogSort.year:
        primary = _year[b].compareTo(_year[a]);
      case CatalogSort.yearAsc:
        primary = _year[a].compareTo(_year[b]);
    }
    return primary != 0 ? primary : _byTitle(a, b);
  }

  /// Compare l'élément [i] au dernier élément de la page précédente.
  int _compareToCursor(int i, CatalogSort sort, CatalogCursor cursor) {
    final title = cursor.title.toLowerCase();
    int byTitle() {
      final c = _titles[i].compareTo(title);
      return c != 0 ? c : _ids[i].compareTo(cursor.id);
    }

    int withTitle(int primary) => primary != 0 ? primary : byTitle();
    switch (sort) {
      case CatalogSort.recentlyAdded:
        return withTitle(cursor.added.compareTo(_sortAdded[i]));
      case CatalogSort.recentlyAddedAsc:
        return withTitle(_sortAdded[i].compareTo(cursor.added));
      case CatalogSort.title:
        return byTitle();
      case CatalogSort.titleDesc:
        final c = title.compareTo(_titles[i]);
        return c != 0 ? c : _ids[i].compareTo(cursor.id);
      case CatalogSort.rating:
        return withTitle(cursor.rating.compareTo(_rating[i]));
      case CatalogSort.ratingAsc:
        return withTitle(_rating[i].compareTo(cursor.rating));
      case CatalogSort.year:
        return withTitle(cursor.year.compareTo(_year[i]));
      case CatalogSort.yearAsc:
        return withTitle(_year[i].compareTo(cursor.year));
    }
  }

  /// Identifiants de la page demandée, dans l'ordre du tri.
  List<String> pageIds(
    CatalogFilter filter,
    CatalogSort sort, {
    required int limit,
    int offset = 0,
    CatalogCursor? after,
  }) {
    final sorted = _sortedMatches(filter, sort);
    var start = offset;
    if (after != null) {
      // Premier élément strictement après le curseur (recherche dichotomique).
      var low = 0;
      var high = sorted.length;
      while (low < high) {
        final mid = (low + high) >> 1;
        if (_compareToCursor(sorted[mid], sort, after) > 0) {
          high = mid;
        } else {
          low = mid + 1;
        }
      }
      start = low;
    }
    if (start >= sorted.length) return const [];
    final end = (start + limit).clamp(0, sorted.length);
    return [for (var i = start; i < end; i++) _ids[sorted[i]]];
  }
}
