import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/features/favorites/favorites_screen.dart';
import 'package:orbit_3d_flutter/features/player/player_route_data.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_compact.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series_compact.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/models/user_preferences.dart';
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/preferences_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';

class _Categories extends VodCategoryFilterNotifier {
  @override
  VodCategoryFilter build() => const VodCategoryFilter(
        subscriptionId: 'sub',
        hiddenVodCategoryIds: {'hidden'},
        hiddenSeriesCategoryIds: {'hidden'},
      );
}

class _NoCategories extends VodCategoryFilterNotifier {
  @override
  VodCategoryFilter build() => const VodCategoryFilter(subscriptionId: 'sub');
}

void main() {
  for (final isMovie in [true, false]) {
    testWidgets(
        'favorites hide unclassified and restricted ${isMovie ? "movies" : "series"}',
        (tester) async {
      final type = isMovie ? ContentType.vod : ContentType.series;
      final entries = [
        for (final id in ['visible', 'blocked', 'unknown'])
          FavoriteEntry(
            type: type,
            id: id,
            title: id,
            streamUrl: 'https://example.test/$id',
          ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preferencesProvider.overrideWithBuild(
              (ref, notifier) => const UserPreferences(),
            ),
            favoritesProvider.overrideWithBuild(
              (ref, notifier) =>
                  {for (final entry in entries) entry.key: entry},
            ),
            contentFilterProvider.overrideWithValue(
              ContentFilter(
                hiddenContentIds: const {},
                hideAdultContent: true,
                hideViolentContent: false,
              ),
            ),
            vodCategoryFilterProvider.overrideWith(_Categories.new),
            activeSubscriptionProvider.overrideWithValue(null),
            downloadTasksStreamProvider
                .overrideWith((ref) => const AsyncData([])),
            moviesProvider
                .overrideWith((ref) => throw StateError('full films loaded')),
            seriesProvider
                .overrideWith((ref) => throw StateError('full series loaded')),
            // Sans index SQLite, la page retombe sur les catalogues compacts.
            catalogDbKeyProvider(CatalogKind.vod)
                .overrideWith((ref) async => null),
            catalogDbKeyProvider(CatalogKind.series)
                .overrideWith((ref) async => null),
            moviesCompactProvider.overrideWith(
              (ref) async => const [
                MovieCompact(
                  id: 'visible',
                  title: 'visible',
                  posterUrl: '',
                  year: 0,
                  genre: '',
                  rating: 0,
                  categoryId: 'shown',
                ),
                MovieCompact(
                  id: 'blocked',
                  title: 'blocked',
                  posterUrl: '',
                  year: 0,
                  genre: '',
                  rating: 0,
                  categoryId: 'hidden',
                ),
              ],
            ),
            seriesCompactProvider.overrideWith(
              (ref) async => const [
                SeriesCompact(
                  id: 'visible',
                  title: 'visible',
                  coverUrl: '',
                  year: 0,
                  genre: '',
                  rating: 0,
                  categoryId: 'shown',
                ),
                SeriesCompact(
                  id: 'blocked',
                  title: 'blocked',
                  coverUrl: '',
                  year: 0,
                  genre: '',
                  rating: 0,
                  categoryId: 'hidden',
                ),
              ],
            ),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: isMovie
                  ? const FavoritesVodSection()
                  : const FavoritesSeriesSection(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('visible'), findsOneWidget);
      expect(find.text('blocked'), findsNothing);
      expect(find.text('unknown'), findsNothing);
    });

    testWidgets(
        'previous ${isMovie ? "movies" : "series"} stay hidden while the filter refreshes',
        (tester) async {
      final filter =
          StateProvider<ContentFilter>((ref) => const ContentFilter.none());
      final movies = Completer<List<MovieCompact>>();
      final series = Completer<List<SeriesCompact>>();
      final entry = FavoriteEntry(
        type: isMovie ? ContentType.vod : ContentType.series,
        id: 'item',
        title: 'item',
        streamUrl: 'https://example.test/item',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preferencesProvider
                .overrideWithBuild((ref, notifier) => const UserPreferences()),
            favoritesProvider
                .overrideWithBuild((ref, notifier) => {entry.key: entry}),
            contentFilterProvider.overrideWith((ref) => ref.watch(filter)),
            vodCategoryFilterProvider.overrideWith(_NoCategories.new),
            activeSubscriptionProvider.overrideWithValue(null),
            downloadTasksStreamProvider
                .overrideWith((ref) => const AsyncData([])),
            catalogDbKeyProvider(CatalogKind.vod)
                .overrideWith((ref) async => null),
            catalogDbKeyProvider(CatalogKind.series)
                .overrideWith((ref) async => null),
            moviesCompactProvider.overrideWith(
              (ref) async {
                if (ref.watch(filter).hideAdultContent) return movies.future;
                return const [
                  MovieCompact(
                    id: 'item',
                    title: 'item',
                    posterUrl: '',
                    year: 0,
                    genre: '',
                    rating: 0,
                    categoryId: 'shown',
                  ),
                ];
              },
            ),
            seriesCompactProvider.overrideWith(
              (ref) async {
                if (ref.watch(filter).hideAdultContent) return series.future;
                return const [
                  SeriesCompact(
                    id: 'item',
                    title: 'item',
                    coverUrl: '',
                    year: 0,
                    genre: '',
                    rating: 0,
                    categoryId: 'shown',
                  ),
                ];
              },
            ),
          ],
          child: MaterialApp(
            locale: const Locale('fr'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: isMovie
                  ? const FavoritesVodSection()
                  : const FavoritesSeriesSection(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('item'), findsOneWidget);
      final container =
          ProviderScope.containerOf(tester.element(find.text('item')));
      container.read(filter.notifier).state = ContentFilter(
        hiddenContentIds: const {},
        hideAdultContent: true,
        hideViolentContent: false,
      );
      await tester.pump();
      expect(find.text('item'), findsNothing);
      movies.complete([]);
      series.complete([]);
      await tester.pumpAndSettle();
      expect(find.text('item'), findsNothing);
    });
  }

  testWidgets('a missing movie favorite remains playable without filters',
      (tester) async {
    const entry = FavoriteEntry(
      type: ContentType.vod,
      id: 'missing',
      title: 'missing',
      streamUrl: 'https://example.test/missing',
    );
    PlayerRouteData? opened;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: FavoritesVodSection()),
        ),
        GoRoute(
          path: '/player',
          builder: (_, state) {
            opened = state.extra as PlayerRouteData;
            return const Scaffold();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithBuild(
            (ref, notifier) => const UserPreferences(),
          ),
          favoritesProvider.overrideWithBuild(
            (ref, notifier) => {entry.key: entry},
          ),
          contentFilterProvider.overrideWithValue(const ContentFilter.none()),
          vodCategoryFilterProvider.overrideWith(_NoCategories.new),
          activeSubscriptionProvider.overrideWithValue(null),
          downloadTasksStreamProvider
              .overrideWith((ref) => const AsyncData([])),
          catalogDbKeyProvider(CatalogKind.vod)
              .overrideWith((ref) async => null),
          moviesCompactProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp.router(
          locale: const Locale('fr'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('missing'));
    await tester.pumpAndSettle();
    expect(opened?.streamUrl, entry.streamUrl);
    expect(opened?.isLocalFile, isFalse);
  });

  testWidgets(
      'offline favorites enforce profile and subscription and play locally',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('orbit-favorites-');
    final file = File('${dir.path}${Platform.pathSeparator}film.mp4')
      ..writeAsBytesSync([1]);
    addTearDown(() => dir.deleteSync(recursive: true));
    DownloadTask task(
      String id, {
      String? subscription = 'current',
      bool snapshot = true,
    }) {
      final movie = Movie(
        id: id,
        title: id,
        description: '',
        posterUrl: '',
        year: 2020,
        genre: '',
        director: '',
        rating: 0,
        pegi: '',
        streamId: id,
        categoryId: 'shown',
      );
      return DownloadTask(
        id: id,
        mediaItemId: id,
        title: id,
        streamUrl: 'https://example.test/$id',
        localPath: file.path,
        contentType: 'vod',
        subscriptionId: subscription,
        status: DownloadStatus.completed,
        createdAt: DateTime(2026),
        metadataSnapshot: snapshot
            ? DownloadMovieSnapshot(
                movie: movie,
                detail: MovieDetail.fromMovie(movie),
              ).encode()
            : null,
      );
    }

    final tasks = [
      task('offline'),
      task('other subscription', subscription: 'other'),
      task('unknown', snapshot: false),
    ];
    PlayerRouteData? opened;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: FavoritesVodSection()),
        ),
        GoRoute(
          path: '/player',
          builder: (_, state) {
            opened = state.extra as PlayerRouteData;
            return const Scaffold();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider
              .overrideWithBuild((ref, notifier) => const UserPreferences()),
          favoritesProvider.overrideWithBuild((ref, notifier) => {}),
          contentFilterProvider.overrideWithValue(
            ContentFilter(
              hiddenContentIds: const {},
              hideAdultContent: true,
              hideViolentContent: false,
            ),
          ),
          vodCategoryFilterProvider.overrideWith(_Categories.new),
          activeSubscriptionProvider.overrideWithValue(
            Subscription(
              id: 'current',
              name: 'current',
              type: SubscriptionType.m3u,
              createdAt: DateTime(2026),
            ),
          ),
          downloadTasksStreamProvider.overrideWith((ref) => AsyncData(tasks)),
          catalogDbKeyProvider(CatalogKind.vod)
              .overrideWith((ref) async => null),
          moviesCompactProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp.router(
          locale: const Locale('fr'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('offline'), findsOneWidget);
    expect(find.text('other subscription'), findsNothing);
    expect(find.text('unknown'), findsNothing);
    await tester.tap(find.text('offline'));
    await tester.pumpAndSettle();
    expect(opened?.streamUrl, file.path);
    expect(opened?.isLocalFile, isTrue);
  });
}
