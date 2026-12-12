part of 'matchmaking_provider.dart';

/// Contexte de scoring d'un groupe, résolu UNE FOIS avant de parcourir le
/// catalogue. Toute donnée calculée ici était auparavant recalculée à chaque
/// élément du catalogue (100 000 items x 4 profils), soit ~2,4 M allocations.
class _GroupScoreContext {
  _GroupScoreContext({
    required this.profiles,
    required this.favoritesPerProfile,
    required this.dismissed,
    required this.seen,
    required this.tmdbTitles,
    required this.hiddenMovies,
    required this.hiddenSeries,
    required this.qualityFor,
  });

  final List<UserProfile> profiles;

  /// Genres favoris normalisés, un par profil, calculés une seule fois.
  final List<List<String>> favoritesPerProfile;
  final Set<String> dismissed;
  final Set<String> seen;
  final Set<String> tmdbTitles;

  /// Catégories masquées par abonnement, séparées par type.
  final Set<String> hiddenMovies;
  final Set<String> hiddenSeries;
  final double Function(Recommendation) qualityFor;
}

/// Score « groupe » borné : on ne conserve que les `limit` meilleures affinités
/// au lieu de matérialiser un `GroupReco` par contenu (~20 Mo par groupe).
///
/// Les films et séries sont séparés pendant le parcours : la liste rendue ne
/// dépasse jamais `limit` éléments par type, au lieu de deux `.where().toList()`
/// sur 100 000 éléments.
class _GroupRanker {
  _GroupRanker(this.ctx, {required this.limit});
  final _GroupScoreContext ctx;
  final int limit;
  final topMovies = <GroupReco>[];
  final topSeries = <GroupReco>[];
  var visited = 0;

  int byCombined(GroupReco a, GroupReco b) {
    final aStrong = a.minAffinity > kStrongAffinityThreshold;
    final bStrong = b.minAffinity > kStrongAffinityThreshold;
    if (aStrong != bStrong) return aStrong ? -1 : 1;
    final c = (b.combined * 100).round().compareTo((a.combined * 100).round());
    if (c != 0) return c;
    final quality = b.quality.compareTo(a.quality);
    if (quality != 0) return quality;
    return _tieKey(a.reco.id).compareTo(_tieKey(b.reco.id));
  }

  void consider(Recommendation reco) {
    if (ctx.dismissed.contains(reco.id)) return;
    // Catégories masquées par l'utilisateur : jamais proposées, quel que soit
    // le score du groupe.
    if (reco.kind == RecommendationKind.movie &&
        ctx.hiddenMovies.contains(reco.categoryId)) {
      return;
    }
    if (reco.kind == RecommendationKind.series &&
        ctx.hiddenSeries.contains(reco.categoryId)) {
      return;
    }

    final affinities = List<double>.filled(ctx.profiles.length, 0);
    var anyPositive = false;
    for (var i = 0; i < ctx.profiles.length; i++) {
      final aff = profileAffinityWithSignals(
        reco,
        ctx.favoritesPerProfile[i],
        seenIds: ctx.seen,
        tmdbTitles: ctx.tmdbTitles,
      );
      affinities[i] = aff;
      if (aff > 0) anyPositive = true;
    }
    if (!anyPositive) return;

    final top = reco.kind == RecommendationKind.movie ? topMovies : topSeries;
    if (top.length >= limit) {
      final minimum = affinities.reduce(math.min);
      final combined = affinities.reduce((a, b) => a + b) / affinities.length;
      final last = top.last;
      final strong = minimum > kStrongAffinityThreshold;
      final lastStrong = last.minAffinity > kStrongAffinityThreshold;
      if ((!strong && lastStrong) ||
          (strong == lastStrong &&
              (combined * 100).round() < (last.combined * 100).round())) {
        return;
      }
    }
    final entry = GroupReco(
      reco: reco,
      affinities: affinities,
      quality: ctx.qualityFor(reco),
    );
    // Rejet rapide : le tas est plein et cet élément n'en fait pas mieux que
    // le pire. Evite l'allocation ET le tri.
    if (top.length >= limit && byCombined(entry, top.last) >= 0) return;
    top.add(entry);
    if (top.length >= limit) {
      top.sort(byCombined);
      if (top.length > limit) top.removeLast();
    }
  }

  Future<void> addMovies(Iterable<Movie> movies) async {
    for (final m in movies) {
      if (++visited % _kYieldEvery == 0) await _yieldToUi();
      consider(Recommendation(kind: RecommendationKind.movie, movie: m));
    }
  }

  Future<void> addSeries(Iterable<Series> series) async {
    for (final s in series) {
      if (++visited % _kYieldEvery == 0) await _yieldToUi();
      consider(Recommendation(kind: RecommendationKind.series, series: s));
    }
  }

  GroupTabMatchmaking finish() {
    topMovies.sort(byCombined);
    topSeries.sort(byCombined);
    return (
      movies: prioritizeStrongGroupAffinity(topMovies),
      series: prioritizeStrongGroupAffinity(topSeries),
    );
  }
}
