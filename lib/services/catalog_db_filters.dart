part of 'catalog_db.dart';

/// Dernière entrée affichée, avec les clés de tri et de départage SQLite.
class CatalogCursor {
  const CatalogCursor({
    required this.id,
    required this.title,
    required this.added,
    required this.rating,
    required this.year,
  });

  factory CatalogCursor.fromMovie(Movie movie) => CatalogCursor(
        id: movie.id,
        title: movie.title,
        added: (movie.addedDate?.millisecondsSinceEpoch ?? 0) ~/ 1000,
        rating: movie.rating,
        year: movie.year,
      );

  factory CatalogCursor.fromSeries(Series series) => CatalogCursor(
        id: series.id,
        title: series.title,
        added: (series.catalogSortDate?.millisecondsSinceEpoch ?? 0) ~/ 1000,
        rating: series.rating,
        year: series.year,
      );

  final String id;
  final String title;
  final int added;
  final double rating;
  final int year;
}

/// Filtre commun aux requêtes de catalogue.
class CatalogFilter {
  const CatalogFilter({
    this.categoryId = '',
    this.hiddenCategories = const {},
    this.onlyIds,
    this.query = '',
    this.hiddenContentIds = const {},
    this.hideAdultContent = false,
    this.hideViolentContent = false,
  });

  /// Catégorie serveur (vide = toutes).
  final String categoryId;

  final Set<String> hiddenCategories;

  /// Restreint à ces identifiants (favoris, récents). `null` = pas de limite.
  final Set<String>? onlyIds;

  /// Recherche sur titre et genre (insensible à la casse).
  final String query;
  final Set<String> hiddenContentIds;
  final bool hideAdultContent;
  final bool hideViolentContent;
}
