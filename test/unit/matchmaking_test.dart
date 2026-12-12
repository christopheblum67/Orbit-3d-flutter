import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/recommendation.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/providers/matchmaking_provider.dart';

Movie _movie(
  String id,
  String title,
  String genre, {
  double rating = 0,
  String description = '',
}) =>
    Movie(
      id: id,
      title: title,
      description: description,
      posterUrl: '',
      year: 2024,
      genre: genre,
      director: '',
      rating: rating,
      pegi: '',
      streamId: 'https://host/u/p/$id',
    );

Series _series(
  String id,
  String title,
  String genre, {
  double rating = 0,
  String description = '',
}) =>
    Series(
      id: id,
      title: title,
      description: description,
      coverUrl: '',
      year: 2024,
      genre: genre,
      director: '',
      rating: rating,
      pegi: '',
      episodes: const [],
    );

void main() {
  group('rankRecommendations', () {
    test('classe par pertinence du genre favori puis par note', () {
      final res = rankRecommendations(
        movies: [
          _movie(
            'a',
            'Aventure Alpha',
            'Aventure',
            rating: 7,
            description: 'Un film d\'action',
          ),
          _movie('b', 'Action Fort', 'Action', rating: 9),
          _movie('c', 'Aventure Bravo', 'Aventure', rating: 5),
        ],
        series: const [],
        favorites: ['Aventure'],
      );
      expect(res.length, 2);
      expect(res.first.title, 'Aventure Alpha');
      expect(res.last.title, 'Aventure Bravo');
    });

    test('mélange films et séries', () {
      final res = rankRecommendations(
        movies: [_movie('m1', 'Film Aventure', 'Aventure')],
        series: [_series('s1', 'Série Aventure', 'Aventure')],
        favorites: ['Aventure'],
      );
      expect(res.length, 2);
      expect(
        res.map((r) => r.kind),
        containsAll(
          [
            RecommendationKind.movie,
            RecommendationKind.series,
          ],
        ),
      );
    });

    test('sans genre favori, montre les mieux notés (note ≥ 6)', () {
      final res = rankRecommendations(
        movies: [
          _movie('x', 'Film moyen', 'Drame', rating: 4),
          _movie('y', 'Film excellent', 'Action', rating: 8),
        ],
        series: const [],
        favorites: [],
      );
      expect(res.isNotEmpty, isTrue);
      expect(res.first.title, 'Film excellent');
      final wellRated = res.every(
        (r) => r.rating >= 6 || r.title == 'Film excellent',
      );
      expect(wellRated, isTrue);
    });

    test('retourne vide si aucun contenu ne matche', () {
      final res = rankRecommendations(
        movies: [_movie('x', 'Drame triste', 'Drame')],
        series: const [],
        favorites: ['Science-Fiction'],
      );
      expect(res, isEmpty);
    });

    test('note ≥ 7 reçoit un bonus de 2', () {
      final res = rankRecommendations(
        movies: [
          _movie('a', 'Bon Film', 'Aventure', rating: 7),
          _movie('b', 'Super Film', 'Aventure', rating: 4),
        ],
        series: const [],
        favorites: ['Aventure'],
      );
      expect(res.first.title, 'Bon Film');
    });
  });

  group('profileAffinity', () {
    test('un seul genre commun reste sous 80 %', () {
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie('a', 'Aventure Alpha', 'Aventure', rating: 5),
      );
      // Un film mono-genre est plafonné (dénominateur mini 3) : un match
      // unique ne vaut pas un « coup de cœur ».
      expect(profileAffinity(reco, ['Aventure']), closeTo(0.553, 0.001));
    });

    test('la formule adoucie donne environ 73 % pour deux genres sur trois',
        () {
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie('a', 'Film', 'Action, Aventure, Horreur', rating: 7),
      );
      final score = profileAffinity(
        reco,
        ['Action', 'Aventure', 'Drame', 'Crime', 'Thriller', 'Fantastique'],
      );
      expect(score, closeTo(0.728, 0.001));
    });

    test('les scores restent bornés même avec des genres proches', () {
      final reco = Recommendation(
        kind: RecommendationKind.series,
        series: _series('s', 'Série', 'Action, Action spéciale', rating: 9),
      );
      expect(profileAffinity(reco, ['Action']), inInclusiveRange(0.0, 1.0));
    });
    test('film sans genre exploitable → repli sur le titre/la description', () {
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie(
          'b',
          'Océan calme',
          '',
          description: 'Une histoire de science-fiction spatiale',
        ),
      );
      final affinity = profileAffinity(reco, ['Science-Fiction']);
      expect(affinity, greaterThan(0));
      expect(affinity, lessThan(1.0));
    });

    test('une description ne suffit plus quand le genre du film est renseigné',
        () {
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie(
          'b2',
          'Océan calme',
          'Drame',
          description: 'Une histoire de science-fiction spatiale',
        ),
      );
      // Le genre « Drame » ne touche aucun favori : la mention en description
      // ne fabrique plus d'affinité (signal trop bruité).
      expect(profileAffinity(reco, ['Science-Fiction']), 0.0);
    });

    test('aucun genre favori → signal faible fondé sur la note uniquement', () {
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie('c', 'Excellent', 'Drame', rating: 8),
      );
      final affinity = profileAffinity(reco, const []);
      expect(affinity, greaterThan(0));
      expect(affinity, lessThan(0.5));
    });

    test('affinité élevée pour un film qui touche plusieurs favoris', () {
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie('d', 'Aventure spatiale', 'Action, Aventure', rating: 7),
      );
      final affinity =
          profileAffinity(reco, ['Action', 'Aventure', 'Science-fiction']);
      expect(affinity, greaterThan(0.7));
    });

    test(
        'régression 36 % : Pinocchio (Horreur, Fantastique, Mystère) vs 6 favoris',
        () {
      // Le profil a un libellé ANGLAIS « fantasy » ; le film est tagué en
      // FRANÇAIS « Fantastique ». Avant la canonisation par jeton, le match
      // échouait et l'affinité tombait à 2/6 + 0.03 = 36 %.
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie(
          'pin',
          'Pinocchio : Déchaîné',
          'Horreur, Fantastique, Mystère',
          rating: 6,
        ),
      );
      final affinity = profileAffinity(
        reco,
        ['horreur', 'thriller', 'crime', 'mystère', 'sci-fi', 'fantasy'],
      );
      expect(affinity, greaterThan(0.6));
    });

    test('« fantasy » (EN) matche « Fantastique » (FR) via les alias', () {
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie('f', 'X', 'Fantastique'),
      );
      expect(profileAffinity(reco, ['fantasy']), greaterThan(0));
    });

    test('les genres du profil correspondent aux libellés TMDB', () {
      for (final (profileGenre, tmdbGenre) in [
        ('Famille', 'Familial'),
        ('Historique', 'Histoire'),
        ('Policier', 'Crime'),
        ('Suspense', 'Thriller'),
        ('SF', 'Science-fiction'),
        ('Comédie dramatique', 'Drame'),
      ]) {
        final reco = Recommendation(
          kind: RecommendationKind.movie,
          movie: _movie('a', 'Film', tmdbGenre),
        );
        expect(profileAffinity(reco, [profileGenre]), greaterThan(0));
      }
    });
  });

  group('GroupReco', () {
    test(
        'combined = moyenne des affinités, overlap = produit, minAffinity = min',
        () {
      final reco = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie('p', 'Partage', 'Action'),
      );
      final grouped = GroupReco(reco: reco, affinities: [0.8, 0.4, 0.6]);
      expect(grouped.combined, closeTo(0.6, 0.0001));
      expect(grouped.overlap, closeTo(0.192, 0.0001));
      expect(grouped.minAffinity, closeTo(0.4, 0.0001));
    });
  });

  group('profileAffinityWithSignals', () {
    final reco = Recommendation(
      kind: RecommendationKind.movie,
      movie: _movie('pp', 'Action Fort', 'Action', rating: 7),
    );

    test('favori (liste) → plus de bonus : signal retiré (liste vidée)', () {
      final base = profileAffinity(reco, ['Action', 'Drame']);
      final withFav = profileAffinityWithSignals(
        reco,
        ['Action', 'Drame'],
        favoriteIds: {'pp'},
      );
      expect(withFav, base);
    });

    test('déjà vu → exclusion (affinité nulle)', () {
      final aff = profileAffinityWithSignals(reco, ['Action'], seenIds: {'pp'});
      expect(aff, 0.0);
    });

    test('sans genres favoris seul le score de note est utilisé', () {
      final highlyRated = Recommendation(
        kind: RecommendationKind.movie,
        movie: _movie('best', 'Film', 'Action', rating: 10),
      );
      for (final favorites in [
        <String>[],
        [' ', ''],
      ]) {
        expect(
          profileAffinityWithSignals(
            highlyRated,
            favorites,
            tmdbTitles: {'film'},
          ),
          0.5,
        );
        expect(
          profileAffinityWithSignals(
            highlyRated,
            favorites,
            seenIds: {'best'},
            tmdbTitles: {'film'},
          ),
          0.0,
        );
      }
    });

    test('titre présent dans TMDB recommandation → léger boost', () {
      final base = profileAffinity(reco, ['Action', 'Drame']);
      final boosted = profileAffinityWithSignals(
        reco,
        ['Action', 'Drame'],
        tmdbTitles: {'action fort'},
      );
      expect(boosted, greaterThan(base));
    });

    test('les signaux se cumulent sans dépasser 1.0', () {
      final aff = profileAffinityWithSignals(
        reco,
        ['Action', 'Drame'],
        favoriteIds: {'pp'},
        tmdbTitles: {'Action Fort'},
      );
      expect(aff, lessThanOrEqualTo(1.0));
    });
  });
}
