part of 'matchmaking_provider.dart';

const int _kYieldEvery = 1500;

Future<void> _yieldToUi() => Future<void>.delayed(Duration.zero);

class _AffinityRanker {
  _AffinityRanker({
    required this.favoriteGenres,
    required this.favoriteIds,
    required this.seenIds,
    required this.tmdbTitles,
    required this.sessionFilters,
    required this.hiddenCategories,
    required this.limit,
    required this.qualityFor,
  });

  final List<String> favoriteGenres;
  final Set<String> favoriteIds;
  final Set<String> seenIds;
  final Set<String> tmdbTitles;
  final Set<String> sessionFilters;
  final Set<String> hiddenCategories;
  final int limit;
  final double Function(Recommendation) qualityFor;
  final top = <ScoredReco>[];
  var visited = 0;

  int byAffinity(ScoredReco a, ScoredReco b) {
    final aStrong = a.affinity > kStrongAffinityThreshold;
    final bStrong = b.affinity > kStrongAffinityThreshold;
    if (aStrong != bStrong) return aStrong ? -1 : 1;
    final c = b.score.compareTo(a.score);
    if (c != 0) return c;
    final quality = b.quality.compareTo(a.quality);
    if (quality != 0) return quality;
    return _tieKey(a.reco.id).compareTo(_tieKey(b.reco.id));
  }

  Future<void> addAll(Iterable<Recommendation> recos) async {
    for (final r in recos) {
      if (++visited % _kYieldEvery == 0) await _yieldToUi();
      // Catégories masquées par l'utilisateur (préférences) : on ne propose pas
      // de contenu qui ne doit pas être visible, quel que soit son score.
      if (hiddenCategories.isNotEmpty &&
          hiddenCategories.contains(r.categoryId)) {
        continue;
      }
      if (sessionFilters.isNotEmpty) {
        // Meme normalisation que `profileAffinity`, sinon un filtre « Science
        // Fiction » ne matche jamais un genre « Science-Fiction ».
        final recoGenre = _normalizeForMatch(r.genre);
        if (!sessionFilters
            .any((f) => recoGenre.contains(_normalizeForMatch(f)))) {
          continue;
        }
      }
      final aff = profileAffinityWithSignals(
        r,
        favoriteGenres,
        favoriteIds: favoriteIds,
        seenIds: seenIds,
        tmdbTitles: tmdbTitles,
      );
      if (aff <= 0) continue;
      // Rejet rapide : le tas est plein et cet élément n'en fait pas mieux que
      // le pire. Evite l'allocation ET le tri.
      final percent = (aff * 100).round();
      if (top.length >= limit) {
        final last = top.last;
        final strong = aff > kStrongAffinityThreshold;
        final lastStrong = last.affinity > kStrongAffinityThreshold;
        if ((!strong && lastStrong) ||
            (strong == lastStrong && percent < last.score)) {
          continue;
        }
      }
      final entry = ScoredReco(
        r,
        percent,
        0,
        r.rating,
        affinity: aff,
        quality: qualityFor(r),
      );
      if (top.length >= limit && byAffinity(entry, top.last) >= 0) continue;
      top.add(entry);
      if (top.length >= limit) {
        top.sort(byAffinity);
        if (top.length > limit) top.removeLast();
      }
    }
  }

  List<ScoredReco> finish() {
    top.sort(byAffinity);
    return prioritizeStrongAffinity(top);
  }
}
