import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/media_card.dart';
import 'package:orbit_3d_flutter/features/series/series_screen.dart';
import 'package:orbit_3d_flutter/features/vod/vod_screen.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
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

void main() {
  setUpAll(() {
    VodScreen.detailWarmEnabled = false;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Le tri par affinité n'existe pas en SQL : il faisait quitter SQLite, et le
  // chemin mémoire ne connaissait ni « Pour vous » ni « Nouveautés ».
  for (final isMovie in [true, false]) {
    final kind = isMovie ? CatalogKind.vod : CatalogKind.series;
    testWidgets(
        '${isMovie ? 'films' : 'series'} keep local categories when sorting by affinity',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('orbit-local-sort-');
      await databaseFactory.setDatabasesPath(dir.path);
      final db = CatalogDb.instance;
      final bytes = Uint8List.fromList([1, 2, 3]);
      final ids = ['A', 'B', 'C'];
      await tester.runAsync(() async {
        if (isMovie) {
          await db.replaceMovies(
            'key',
            CatalogDb.signatureOf(bytes, ids.length),
            [
              for (final id in ids)
                Movie(
                  id: id,
                  title: id,
                  description: '',
                  posterUrl: '',
                  year: 2024,
                  genre: '',
                  director: '',
                  rating: 7,
                  pegi: '',
                  streamId: id,
                  categoryId: 'cat',
                ),
            ],
          );
        } else {
          await db.replaceSeries(
            'key',
            CatalogDb.signatureOf(bytes, ids.length),
            [
              for (final id in ids)
                Series(
                  id: id,
                  title: id,
                  description: '',
                  coverUrl: '',
                  year: 2024,
                  genre: '',
                  director: '',
                  rating: 7,
                  pegi: '',
                  episodes: const [],
                  categoryId: 'cat',
                ),
            ],
          );
        }
      });
      final favorites = [
        for (final id in ['A', 'C'])
          FavoriteEntry(
            type: isMovie ? ContentType.vod : ContentType.series,
            id: id,
            title: id,
            streamUrl: 'https://example.test/$id',
          ),
      ];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          preferencesProvider.overrideWith(_Preferences.new),
          activeSubscriptionProvider.overrideWithValue(null),
          vodCategoryFilterProvider.overrideWith(_Filters.new),
          favoritesProvider.overrideWithBuild(
            (ref, notifier) => {for (final f in favorites) f.key: f},
          ),
          recentlyWatchedProvider.overrideWithBuild((ref, notifier) => {}),
          profileAffinityScorerProvider.overrideWith((ref) => null),
          tmdbAffinityServiceProvider.overrideWithValue(_Tmdb()),
          catalogDbKeyProvider(kind).overrideWith((ref) async => 'key'),
          vodCategoriesProvider.overrideWith((ref) async => []),
          seriesCategoriesProvider.overrideWith((ref) async => []),
          vodGridEnrichmentsProvider.overrideWith((ref) async => {}),
          movieXtreamPosterProvider.overrideWith((ref, movie) async => null),
          movieTmdbPosterProvider.overrideWith((ref, movie) async => null),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: isMovie ? const VodScreen() : const SeriesScreen(),
        ),
      ));

      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump(const Duration(milliseconds: 60));
        }
      }

      List<String> titles() => tester
          .widgetList<MediaCard>(find.byType(MediaCard))
          .map((c) => c.title)
          .toList()
        ..sort();

      Finder railEntry(String name) =>
          find.textContaining(name, findRichText: true);

      await settle();
      await tester.tap(railEntry('Favorites'));
      await settle();
      expect(titles(), ['A', 'C']);

      await tester.tap(find.byTooltip('Sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('By affinity'));
      await settle();
      expect(titles(), ['A', 'C']);
      expect(railEntry('New releases'), findsOneWidget);
      expect(railEntry('For You'), findsOneWidget);

      await tester.tap(railEntry('New releases'));
      await settle();
      expect(titles(), ['A', 'B', 'C']);
      expect(railEntry('New releases'), findsOneWidget);
      expect(railEntry('For You'), findsOneWidget);

      await tester.runAsync(() async {
        await db.closeForTesting();
        dir.deleteSync(recursive: true);
      });
    });
  }
}
