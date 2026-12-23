import 'dart:typed_data';

import 'package:orbit_3d_flutter/services/catalog_db.dart';

/// Séparateur entre le titre et le genre dans `search_key`.
const String _keySeparator = '\u0001';

/// Copie en mémoire des colonnes de recherche d'un catalogue (≈ 8 Mo pour
/// 40 000 titres) : filtre, tri et pagination s'y font en quelques ms, là où la
/// lecture de l'index SQLite coûtait 2,6 à 3,4 s par frappe sur la TV (mesuré).
/// Seules les lignes de la page affichée sont ensuite lues dans la base.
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

  /// Colonnes lues dans l'index SQLite couvrant, dans cet ordre.
  static const String columns =
      'id, search_key, category_id, sort_added, rating, year, is_adult, is_violent';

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

  static int _int(Object? v) => v is num ? v.toInt() : 0;

  factory CatalogMemoryIndex.fromRows(
    List<Map<String, Object?>> rows, {
    required int revision,
  }) {
    final n = rows.length;
    final ids = List<String>.filled(n, '');
    final keys = List<String>.filled(n, '');
    final categories = List<String>.filled(n, '');
    final added = Int64List(n);
    final rating = Float64List(n);
    final year = Int32List(n);
    final adult = Int8List(n);
    final violent = Int8List(n);
    for (var i = 0; i < n; i++) {
      final row = rows[i];
      ids[i] = row['id'] as String;
      keys[i] = row['search_key'] as String;
      categories[i] = row['category_id'] as String;
      added[i] = _int(row['sort_added']);
      final r = row['rating'];
      rating[i] = r is num ? r.toDouble() : 0;
      year[i] = _int(row['year']);
      adult[i] = _int(row['is_adult']);
      violent[i] = _int(row['is_violent']);
    }
    return CatalogMemoryIndex._(
      revision: revision,
      ids: ids,
      searchKeys: keys,
      categoryIds: categories,
      sortAdded: added,
      rating: rating,
      year: year,
      adult: adult,
      violent: violent,
    );
  }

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
