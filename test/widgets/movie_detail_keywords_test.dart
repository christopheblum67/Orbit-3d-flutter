import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/keywords_panel.dart';
import 'package:orbit_3d_flutter/features/downloads/widgets/download_button.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/features/vod/movie_detail_screen.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';

class _EmptyProgress extends PlaybackProgressService {
  @override
  PlaybackProgress? get(String id) => null;
}

Future<void> _pumpDetail(
  WidgetTester tester, {
  required Size size,
  required List<String> keywords,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final movie = Movie(
    id: '1',
    title: 'Film test',
    description: '',
    posterUrl: '',
    year: 2020,
    genre: 'Action, Drame',
    director: '',
    rating: 0,
    pegi: '',
    streamId: '',
  );
  final detail = MovieDetail.fromMovie(movie).copyWith(keywords: keywords);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => MovieDetailScreen(movie: movie),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        movieDetailProvider(movie).overrideWith((ref) async => detail),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        playbackProgressServiceProvider.overrideWith((ref) => _EmptyProgress()),
        downloadTasksStreamProvider.overrideWith((ref) => const AsyncData([])),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  test('keywordPanelItems prefers keywords, falls back to genres, caps items',
      () {
    expect(keywordPanelItems(['a', 'b'], 'Action'), ['a', 'b']);
    expect(keywordPanelItems(const [], 'Action, Drame | Sci-Fi'),
        ['Action', 'Drame', 'Sci-Fi'],);
    expect(
      keywordPanelItems([for (var i = 0; i < 30; i++) '$i'], '').length,
      15,
    );
  });

  testWidgets('wide screens put the keywords to the right of the poster',
      (tester) async {
    await _pumpDetail(
      tester,
      size: const Size(1000, 700),
      keywords: ['espace', 'robot', 'survie'],
    );
    final chip = find.widgetWithText(Chip, 'espace');
    expect(chip, findsOneWidget);
    expect(find.widgetWithText(Chip, 'survie'), findsOneWidget);
    expect(
      tester.getTopLeft(chip).dy,
      lessThan(tester.getTopLeft(find.text('Démarrer')).dy),
    );
  });

  testWidgets('narrow screens keep the keywords below the action buttons',
      (tester) async {
    await _pumpDetail(
      tester,
      size: const Size(600, 900),
      keywords: ['espace', 'robot'],
    );
    final chip = find.widgetWithText(Chip, 'espace');
    expect(chip, findsOneWidget);
    expect(
      tester.getTopLeft(chip).dy,
      greaterThan(tester.getTopLeft(find.text('Démarrer')).dy),
    );
  });

  testWidgets('keywords are compact fully-rounded pills', (tester) async {
    await _pumpDetail(
      tester,
      size: const Size(1000, 700),
      keywords: ['espace'],
    );
    final chip = tester.widget<Chip>(find.widgetWithText(Chip, 'espace'));
    expect(chip.shape, isA<StadiumBorder>());
    expect(chip.labelStyle?.fontSize, lessThanOrEqualTo(10));
    expect(
      tester.getSize(find.widgetWithText(Chip, 'espace')).height,
      lessThanOrEqualTo(22),
    );
  });

  for (final width in [1000.0, 600.0]) {
    testWidgets('no app bar: favorite and download sit above the keywords '
        '(width $width)', (tester) async {
      await _pumpDetail(
        tester,
        size: Size(width, 900),
        keywords: ['espace'],
      );
      expect(find.byType(AppBar), findsNothing);
      expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
      final favorite = find.byType(FavoriteToggle);
      final download = find.byType(DownloadButton);
      expect(favorite, findsOneWidget);
      expect(download, findsOneWidget);
      final chipTop =
          tester.getTopLeft(find.widgetWithText(Chip, 'espace')).dy;
      expect(tester.getBottomLeft(favorite).dy, lessThanOrEqualTo(chipTop));
      expect(tester.getBottomLeft(download).dy, lessThanOrEqualTo(chipTop));

      // Titre à gauche, favori et téléchargement alignés à droite, sur la
      // même ligne.
      final title = find.text('Mots-clés');
      expect(title, findsOneWidget);
      expect(
        (tester.getCenter(title).dy - tester.getCenter(favorite).dy).abs(),
        lessThan(8),
      );
      final panel = find.byType(KeywordsPanel);
      expect(
        tester.getTopLeft(favorite).dx,
        greaterThan(tester.getTopLeft(title).dx + 40),
      );
      expect(
        tester.getTopRight(download).dx,
        closeTo(tester.getTopRight(panel).dx, 1),
      );
    });
  }

  testWidgets('genres stand in when a film has no keywords', (tester) async {
    await _pumpDetail(
      tester,
      size: const Size(1000, 700),
      keywords: const [],
    );
    expect(find.widgetWithText(Chip, 'Action'), findsOneWidget);
    expect(find.widgetWithText(Chip, 'Drame'), findsOneWidget);
  });
}
