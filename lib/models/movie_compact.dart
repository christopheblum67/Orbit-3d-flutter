import 'package:orbit_3d_flutter/core/utils/media_meta.dart';
import 'package:orbit_3d_flutter/core/utils/new_content.dart';
import 'package:orbit_3d_flutter/models/movie.dart';

/// Version allégée de [Movie] pour les listes/grilles.
///
/// Ne contient que les champs nécessaires à l'affichage en grille/liste.
/// La description, le casting, l'équipe technique et l'URL de stream
/// sont chargés à la demande par les providers de contenu.
class MovieCompact {
  const MovieCompact({
    required this.id,
    required this.title,
    required this.posterUrl,
    required this.year,
    required this.genre,
    required this.rating,
    required this.categoryId,
    this.streamId = '',
    this.containerExtension = '',
    this.pegi,
    this.addedDate,
  });

  final String id;
  final String title;
  final String posterUrl;
  final int year;
  final String genre;
  final double rating;
  final String categoryId;
  final String streamId;
  final String containerExtension;
  final String? pegi;
  final DateTime? addedDate;

  /// Crée un [MovieCompact] à partir d'un [Movie] complet.
  factory MovieCompact.fromMovie(Movie movie) {
    return MovieCompact(
      id: movie.id,
      title: movie.title,
      posterUrl: movie.posterUrl,
      year: movie.year,
      genre: movie.genre,
      rating: movie.rating,
      categoryId: movie.categoryId,
      streamId: movie.streamId,
      containerExtension: movie.containerExtension,
      pegi: movie.pegi,
      addedDate: movie.addedDate,
    );
  }

  /// Crée un [MovieCompact] à partir d'un JSON (API Xtream).
  factory MovieCompact.fromJson(Map<String, dynamic> json) {
    return MovieCompact(
      id: json['id']?.toString() ?? json['stream_id']?.toString() ?? '',
      title: json['name']?.toString() ?? '',
      posterUrl:
          json['stream_icon']?.toString() ?? json['poster']?.toString() ?? '',
      year: int.tryParse(json['year']?.toString() ?? '') ?? 0,
      genre: json['genre']?.toString() ?? '',
      rating: double.tryParse(json['rating']?.toString() ?? '') ?? 0.0,
      categoryId: json['category_id']?.toString() ?? '',
      streamId: json['stream_id']?.toString() ?? json['id']?.toString() ?? '',
      containerExtension: json['container_extension']?.toString() ?? '',
      pegi: json['pegi']?.toString() ?? json['age']?.toString(),
      addedDate: _addedDate(json['added']),
    );
  }

  /// Un film reste nouveau pendant trois jours après son ajout.
  bool get isNew => isRecentlyAdded(addedDate);

  /// Label PEGI formaté pour l'affichage.
  String? get pegiLabel => pegi != null ? ageBadgeLabel(pegi!) : null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MovieCompact &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'MovieCompact(id: $id, title: $title)';

  static DateTime? _addedDate(Object? raw) {
    final seconds = int.tryParse(raw?.toString() ?? '');
    return seconds == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  }
}
