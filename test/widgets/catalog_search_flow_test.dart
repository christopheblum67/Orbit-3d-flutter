import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/media_card.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/features/series/series_screen.dart';
import 'package:orbit_3d_flutter/features/vod/vod_screen.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/tmdb_rank_entry.dart';
import 'package:orbit_3d_flutter/models/user_preferences.dart';
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/matchmaking_provider.dart';
import 'package:orbit_3d_flutter/providers/preferences_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:orbit_3d_flutter/services/tmdb_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Preferences extends PreferencesNotifier {
  @override
  UserPreferences build() => const UserPreferences();
}

class _Filters extends VodCategoryFilterNotifier {
  @override
  VodCategoryFilter build() => const VodCategoryFilter(subscriptionId: 'sub');
}

class _Tmdb implements TmdbService {
  @override
  TmdbRankEntry? peekMovieLight(String title, {int? year}) => null;
  @override
  TmdbRankEntry? peekTvLight(String title, {int? year}) => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _titles = ['|FR| Chat noir', '|EN| Chat noir', 'Chaton', 'Robot'];

/// Écran Films ou Séries sur une vraie base SQLite temporaire.
class _Harness {
  _Harness(this.tester, this.dir, this.router);

  final WidgetTester tester;
  final Directory dir;
  final GoRouter router;

  Future<void> settle() async {
    for (var i = 0; i < 14; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  int get cards => tester.widgetList<MediaCard>(find.byType(MediaCard)).length;

  String get fieldText =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  Future<void> close() async {
    await tester.runAsync(() async {
      await CatalogDb.instance.closeForTesting();
      dir.deleteSync(recursive: true);
    });
  }
}

Future<_Harness> _open(
  WidgetTester tester, {
  required bool isMovie,
  bool tv = false,
}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final dir = Directory.systemTemp.createTempSync('orbit-search-flow-');
  await databaseFactory.setDatabasesPath(dir.path);
  final db = CatalogDb.instance;
  final bytes = Uint8List.fromList([1, 2, 3]);
  await tester.runAsync(() async {
    if (isMovie) {
      await db.replaceMovies('key', CatalogDb.signatureOf(bytes, 4), [
        for (final (i, t) in _titles.indexed)
          Movie(
            id: 'm$i',
            title: t,
            description: '',
            posterUrl: '',
            year: 2024,
            genre: '',
            director: '',
            rating: 7.0 - i,
            pegi: '',
            streamId: 'm$i',
            categoryId: 'cat',
          ),
      ]);
    } else {
      await db.replaceSeries('key', CatalogDb.signatureOf(bytes, 4), [
        for (final (i, t) in _titles.indexed)
          Series(
            id: 's$i',
            title: t,
            description: '',
            coverUrl: '',
            year: 2024,
            genre: '',
            director: '',
            rating: 7.0 - i,
            pegi: '',
            episodes: const [],
            categoryId: 'cat',
          ),
      ]);
    }
  });

  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => isMovie ? const VodScreen() : const SeriesScreen(),
      ),
      GoRoute(
        path: isMovie ? '/vod/detail' : '/series/detail',
        builder: (_, __) =>
            Scaffold(appBar: AppBar(title: const Text('Fiche'))),
      ),
    ],
  );
  addTearDown(router.dispose);
  final tvMode = TvModeNotifier();
  if (tv) tvMode.enable();
  addTearDown(tvMode.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      tvModeNotifierProvider.overrideWithValue(tvMode),
      preferencesProvider.overrideWith(_Preferences.new),
      activeSubscriptionProvider.overrideWithValue(null),
      vodCategoryFilterProvider.overrideWith(_Filters.new),
      favoritesProvider.overrideWithBuild((ref, notifier) => {}),
      recentlyWatchedProvider.overrideWithBuild((ref, notifier) => {}),
      profileAffinityScorerProvider.overrideWith((ref) => null),
      tmdbAffinityServiceProvider.overrideWithValue(_Tmdb()),
      catalogDbKeyProvider(isMovie ? CatalogKind.vod : CatalogKind.series)
          .overrideWith((ref) async => 'key'),
      vodCategoriesProvider.overrideWith((ref) async => []),
      seriesCategoriesProvider.overrideWith((ref) async => []),
      vodGridEnrichmentsProvider.overrideWith((ref) async => {}),
      movieXtreamPosterProvider.overrideWith((ref, movie) async => null),
      movieTmdbPosterProvider.overrideWith((ref, movie) async => null),
      movieRealGenreProvider
          .overrideWith((ref, query) async => query.catalogGenre),
      seriesRealGenreProvider
          .overrideWith((ref, query) async => query.catalogGenre),
    ],
    child: MaterialApp.router(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      routerConfig: router,
    ),
  ));
  return _Harness(tester, dir, router);
}

void main() {
  setUpAll(() {
    VodScreen.detailWarmEnabled = false;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final isMovie in [true, false]) {
    final label = isMovie ? 'films' : 'series';

    testWidgets('$label : pré-recherche dès 3 lettres, puis mots-clés retirés',
        (tester) async {
      final h = await _open(tester, isMovie: isMovie);
      // Les propositions sont les lignes à icône loupe, hors champ de saisie.
      final suggestionRows = find.byIcon(Icons.search).hitTestable();

      await h.settle();
      expect(h.cards, 4);

      // Moins de 3 lettres : ni filtre, ni propositions.
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'ch');
      await h.settle();
      expect(h.cards, 4);
      expect(suggestionRows, findsOneWidget);

      // Dès 3 lettres : la grille est filtrée et les titres proposés,
      // dédoublonnés et sans étiquette de langue.
      await tester.enterText(find.byType(TextField), 'cha');
      await h.settle();
      expect(h.cards, 3);
      expect(suggestionRows, findsNWidgets(1 + 2));
      expect(find.text('Chat noir'), findsWidgets);
      expect(find.text('Chaton'), findsWidgets);

      // Choisir un titre le recopie et filtre dessus.
      await tester.tap(find.text('Chat noir').first);
      await h.settle();
      expect(h.fieldText, 'Chat noir');
      expect(h.cards, 2);
      expect(suggestionRows, findsOneWidget);

      // Fiche ouverte puis refermée : les mots-clés sont retirés.
      await tester.tap(find.byType(MediaCard).first);
      await tester.pumpAndSettle();
      expect(find.text('Fiche'), findsOneWidget);
      h.router.pop();
      await tester.pumpAndSettle();
      await h.settle();
      expect(h.fieldText, isEmpty);
      expect(h.cards, 4);

      // Changer de catégorie retire aussi les mots-clés.
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'robot');
      await h.settle();
      expect(h.cards, 1);
      await tester.tap(find.textContaining('Favorites', findRichText: true));
      await h.settle();
      expect(h.fieldText, isEmpty);

      // Le bouton ✕ vide le champ à la main.
      await tester.tap(find.textContaining('All', findRichText: true).first);
      await h.settle();
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'robot');
      await h.settle();
      expect(h.cards, 1);
      await tester.tap(find.byIcon(Icons.close));
      await h.settle();
      expect(h.fieldText, isEmpty);
      expect(h.cards, 4);

      await h.close();
    });
  }

  testWidgets(
      'télécommande : flèche bas vers les propositions, OK choisit, '
      "rouvrir la recherche repart d'un champ vide", (tester) async {
    final h = await _open(tester, isMovie: true, tv: true);
    await h.settle();

    // OK sur le champ ouvre la saisie.
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'cha');
    await h.settle();
    expect(h.cards, 3);

    // Flèche bas : le focus entre dans la liste (le champ cesse d'éditer).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await h.settle();
    final focus = FocusManager.instance.primaryFocus;
    expect(focus, isNotNull);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Chaton').first,
          matching: find.byType(TvFocus),
        ),
        matching: find.byType(InkWell),
      ),
      findsOneWidget,
    );

    // OK choisit la proposition (la première : « Chaton »).
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await h.settle();
    expect(h.fieldText, 'Chaton');
    expect(h.cards, 1);

    // Le focus est revenu sur le champ : OK ouvre la recherche à vide.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await h.settle();
    expect(h.fieldText, isEmpty);
    expect(h.cards, 4);

    await h.close();
  });
}
