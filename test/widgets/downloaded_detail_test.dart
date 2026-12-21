import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/navigation/app_router.dart' as app;
import 'package:orbit_3d_flutter/features/downloads/downloads_screen.dart';
import 'package:orbit_3d_flutter/features/player/player_route_data.dart';
import 'package:orbit_3d_flutter/features/series/episode_detail_screen.dart';
import 'package:orbit_3d_flutter/features/series/series_detail_screen.dart';
import 'package:orbit_3d_flutter/features/vod/movie_detail_screen.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/models/user_preferences.dart';
import 'package:orbit_3d_flutter/providers/preferences_provider.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';

class _EmptyProgress extends PlaybackProgressService {
  @override
  PlaybackProgress? get(String id) => null;
}

class _HiddenCategoryFilter extends VodCategoryFilterNotifier {
  @override
  VodCategoryFilter build() => const VodCategoryFilter(
        subscriptionId: 'sub',
        hiddenVodCategoryIds: {'hidden'},
      );
}

Movie _movie(String id, {String description = '', String categoryId = ''}) => Movie(
      id: id,
      title: id,
      description: description,
      posterUrl: '',
      year: 2020,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      streamId: id,
      categoryId: categoryId,
    );

DownloadTask _task(Movie movie,
        {String path = '', bool snapshot = true, String? subscriptionId,}) =>
    DownloadTask(
      id: movie.id,
      mediaItemId: movie.id,
      title: movie.title,
      streamUrl: 'https://example.test/film',
      localPath: path,
      contentType: 'vod',
      subscriptionId: subscriptionId,
      status: DownloadStatus.completed,
      createdAt: DateTime(2026),
      metadataSnapshot: snapshot
          ? DownloadMovieSnapshot(
              movie: movie,
              detail: MovieDetail.fromMovie(movie)
                  .copyWith(description: 'Synopsis enregistré'),
            ).encode()
          : null,
    );

void main() {
  testWidgets('application router opens saved episode and series details',
      (tester) async {
    final episode = Episode(
      id: 'episode',
      title: 'Épisode enregistré',
      season: 1,
      episodeNumber: 1,
      streamId: 'episode.mp4',
    );
    final series = Series(
      id: 'serie',
      title: 'Série enregistrée',
      description: 'Synopsis sauvegardé',
      coverUrl: '',
      year: 2020,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      episodes: [episode],
    );
    final snapshot = DownloadEpisodeSnapshot(series: series, episode: episode);
    final task = DownloadTask(
      id: 'task',
      mediaItemId: episode.id,
      title: episode.title,
      streamUrl: 'https://example.test/episode',
      contentType: 'series',
      seriesId: series.id,
      status: DownloadStatus.completed,
      createdAt: DateTime(2026),
      metadataSnapshot: snapshot.encode(),
    );
    app.router.go('/episode/detail', extra: (snapshot, task));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => null),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        playbackProgressServiceProvider.overrideWith((ref) => _EmptyProgress()),
        contentFilterProvider.overrideWith((ref) => const ContentFilter.none()),
        downloadTasksStreamProvider.overrideWith((ref) => AsyncData([task])),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: app.router,
      ),
    ),);
    await tester.pumpAndSettle();
    expect(find.byType(EpisodeDetailScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Séries'));
    await tester.pumpAndSettle();
    expect(find.byType(OfflineSeriesDetailScreen), findsOneWidget);
    expect(find.text('Synopsis sauvegardé'), findsOneWidget);
    app.router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(EpisodeDetailScreen), findsOneWidget);
  });

  testWidgets('subscription change blocks an already open download',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('orbit-offline-test-');
    final file = File('${dir.path}${Platform.pathSeparator}film.mp4')
      ..writeAsBytesSync([1]);
    addTearDown(() => dir.deleteSync(recursive: true));
    final task = _task(_movie('Film'), path: file.path, subscriptionId: 'one');
    Subscription subscription(String id) => Subscription(
          id: id,
          name: id,
          type: SubscriptionType.m3u,
          createdAt: DateTime(2026),
        );
    final active = StateProvider<Subscription?>((ref) => subscription('one'));
    var played = false;
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(body: DownloadList(tasks: [task])),
      ),
      GoRoute(
        path: '/vod/detail',
        builder: (_, state) {
          final (snapshot, download) =
              state.extra as (DownloadMovieSnapshot, DownloadTask);
          return MovieDetailScreen(
            movie: snapshot.movie,
            offlineDetail: snapshot.detail,
            offlineTask: download,
          );
        },
      ),
      GoRoute(
        path: '/player',
        builder: (_, __) {
          played = true;
          return const Scaffold();
        },
      ),
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => ref.watch(active)),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        playbackProgressServiceProvider.overrideWith((ref) => _EmptyProgress()),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.tap(find.text('Film'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MovieDetailScreen)),
    );
    container.read(active.notifier).state = subscription('two');
    await tester.pump();
    await tester.tap(find.text('Démarrer'));
    await tester.pumpAndSettle();
    expect(played, isFalse);
    expect(find.text('Détail indisponible'), findsWidgets);
  });

  testWidgets('changed parental filter blocks playback from an open fiche',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('orbit-offline-test-');
    final file = File('${dir.path}${Platform.pathSeparator}film.mp4')
      ..writeAsBytesSync([1]);
    addTearDown(() => dir.deleteSync(recursive: true));
    final movie = _movie('Film', description: 'Une histoire de violence');
    final task = _task(movie, path: file.path);
    final filterState = StateProvider<ContentFilter>(
      (ref) => const ContentFilter.none(),
    );
    var played = false;
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(body: DownloadList(tasks: [task])),
      ),
      GoRoute(
        path: '/vod/detail',
        builder: (_, state) {
          final (snapshot, download) =
              state.extra as (DownloadMovieSnapshot, DownloadTask);
          return MovieDetailScreen(
            movie: snapshot.movie,
            offlineDetail: snapshot.detail,
            offlineTask: download,
          );
        },
      ),
      GoRoute(
        path: '/player',
        builder: (_, __) {
          played = true;
          return const Scaffold();
        },
      ),
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => null),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        playbackProgressServiceProvider.overrideWith((ref) => _EmptyProgress()),
        contentFilterProvider.overrideWith((ref) => ref.watch(filterState)),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.tap(find.text('Film'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MovieDetailScreen)),
    );
    container.read(filterState.notifier).state = ContentFilter(
      hiddenContentIds: const {},
      hideAdultContent: false,
      hideViolentContent: true,
    );
    await tester.pump();
    await tester.tap(find.text('Démarrer'));
    await tester.pumpAndSettle();
    expect(played, isFalse);
    expect(find.text('Détail indisponible'), findsWidgets);
  });

  testWidgets('a file removed after opening the fiche cannot be played',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('orbit-offline-test-');
    final file = File('${dir.path}${Platform.pathSeparator}film.mp4')
      ..writeAsBytesSync([1]);
    addTearDown(() => dir.deleteSync(recursive: true));
    final task = _task(_movie('Film'), path: file.path);
    var played = false;
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(body: DownloadList(tasks: [task])),
      ),
      GoRoute(
        path: '/vod/detail',
        builder: (_, state) {
          final (snapshot, download) =
              state.extra as (DownloadMovieSnapshot, DownloadTask);
          return MovieDetailScreen(
            movie: snapshot.movie,
            offlineDetail: snapshot.detail,
            offlineTask: download,
          );
        },
      ),
      GoRoute(
        path: '/player',
        builder: (_, __) {
          played = true;
          return const Scaffold();
        },
      ),
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => null),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        playbackProgressServiceProvider.overrideWith((ref) => _EmptyProgress()),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.tap(find.text('Film'));
    await tester.pumpAndSettle();
    file.deleteSync();
    await tester.tap(find.text('Démarrer'));
    await tester.pump();
    expect(played, isFalse);
    expect(find.textContaining('film.mp4'), findsOneWidget);
  });

  testWidgets('download detail opens without enrichment and plays local file',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('orbit-offline-test-');
    final file = File('${dir.path}${Platform.pathSeparator}film.mp4');
    file.writeAsBytesSync([1]);
    addTearDown(() => dir.deleteSync(recursive: true));
    final task = _task(_movie('Film'), path: file.path);
    PlayerRouteData? opened;
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => Scaffold(body: DownloadList(tasks: [task])),),
      GoRoute(
        path: '/vod/detail',
        builder: (_, state) {
          final (snapshot, download) =
              state.extra as (DownloadMovieSnapshot, DownloadTask);
          return MovieDetailScreen(
            movie: snapshot.movie,
            offlineDetail: snapshot.detail,
            offlineTask: download,
          );
        },
      ),
      GoRoute(
        path: '/player',
        builder: (_, state) {
          opened = state.extra as PlayerRouteData;
          return const Scaffold(body: Text('Lecteur'));
        },
      ),
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => null),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        playbackProgressServiceProvider.overrideWith((ref) => _EmptyProgress()),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.tap(find.text('Film'));
    await tester.pumpAndSettle();
    expect(find.text('Synopsis enregistré'), findsOneWidget);
    await tester.tap(find.text('Démarrer'));
    await tester.pumpAndSettle();
    expect(opened?.streamUrl, file.path);
    expect(opened?.isLocalFile, true);
    expect(opened?.progressId, contains('movie-Film'));
  });

  testWidgets('restricted profile hides classified and unknown old downloads',
      (tester) async {
    final allowed = _task(_movie('Autorisé', description: 'Une famille'));
    final hidden =
        _task(_movie('Masqué', description: 'Une histoire de violence'));
    final legacy = _task(_movie('Ancien'), snapshot: false);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => null),
        contentFilterProvider.overrideWith((ref) => ContentFilter(
              hiddenContentIds: const {},
              hideAdultContent: false,
              hideViolentContent: true,
            ),),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: DownloadList(tasks: [allowed, hidden, legacy])),
      ),
    ),);
    expect(find.text('Autorisé'), findsOneWidget);
    expect(find.text('Masqué'), findsNothing);
    expect(find.text('Ancien'), findsNothing);
    // Les éléments masqués sont annoncés, pas passés sous silence.
    expect(
      find.text(
        '2 téléchargement(s) masqué(s) par le contrôle parental ou les '
        'catégories masquées.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('downloaded episode opens its saved fiche and local player',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('orbit-offline-test-');
    final file = File('${dir.path}${Platform.pathSeparator}episode.mp4');
    file.writeAsBytesSync([1]);
    addTearDown(() => dir.deleteSync(recursive: true));
    final episode = Episode(
      id: 'episode',
      title: 'Départ',
      season: 1,
      episodeNumber: 2,
      streamId: 'episode.mp4',
    );
    final series = Series(
      id: 'serie',
      title: 'Ma série',
      description: 'Synopsis de la série',
      coverUrl: '',
      year: 2020,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      episodes: [
        episode,
        Episode(
          id: 'other',
          title: 'Non téléchargé',
          season: 1,
          episodeNumber: 3,
          streamId: 'other.mp4',
        ),
      ],
    );
    final task = DownloadTask(
      id: 'task',
      mediaItemId: episode.id,
      title: 'Épisode enregistré',
      streamUrl: 'https://example.test/episode',
      localPath: file.path,
      contentType: 'series',
      seriesId: series.id,
      seasonNumber: episode.season,
      episodeNumber: episode.episodeNumber,
      status: DownloadStatus.completed,
      createdAt: DateTime(2026),
      metadataSnapshot: DownloadEpisodeSnapshot(
        series: series,
        episode: episode,
        detail: SeriesDetail.fromSeries(series)
            .copyWith(description: 'Synopsis enrichi sauvegardé'),
      ).encode(),
    );
    final otherEpisode = Episode(
      id: 'downloaded-other',
      title: 'Deuxième téléchargement',
      season: 2,
      episodeNumber: 1,
      streamId: 'other.mp4',
    );
    final secondTask = DownloadTask(
      id: 'second',
      mediaItemId: otherEpisode.id,
      title: otherEpisode.title,
      streamUrl: 'https://example.test/other',
      contentType: 'series',
      seriesId: series.id,
      status: DownloadStatus.completed,
      createdAt: DateTime(2026),
      metadataSnapshot: DownloadEpisodeSnapshot(
        series: series,
        episode: otherEpisode,
      ).encode(),
    );
    PlayerRouteData? opened;
    final filterState = StateProvider<ContentFilter>(
      (ref) => const ContentFilter.none(),
    );
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(body: DownloadList(tasks: [task])),
      ),
      GoRoute(
        path: '/episode/detail',
        builder: (_, state) {
          final (snapshot, download) =
              state.extra as (DownloadEpisodeSnapshot, DownloadTask);
          return EpisodeDetailScreen(
            series: snapshot.series,
            episode: snapshot.episode,
            offlineTask: download,
          );
        },
      ),
      GoRoute(
        path: '/series/offline-detail',
        builder: (_, state) =>
            OfflineSeriesDetailScreen(task: state.extra as DownloadTask),
      ),
      GoRoute(
        path: '/player',
        builder: (_, state) {
          opened = state.extra as PlayerRouteData;
          return const Scaffold(body: Text('Lecteur'));
        },
      ),
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => null),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        playbackProgressServiceProvider.overrideWith((ref) => _EmptyProgress()),
        contentFilterProvider.overrideWith((ref) => ref.watch(filterState)),
        downloadTasksStreamProvider.overrideWith(
          (ref) => AsyncData([task, secondTask]),
        ),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.tap(find.text('Épisode enregistré'));
    await tester.pumpAndSettle();
    expect(find.text('Synopsis de la série'), findsOneWidget);
    await tester.tap(find.byTooltip('Séries'));
    await tester.pumpAndSettle();
    expect(find.text('Synopsis enrichi sauvegardé'), findsOneWidget);
    expect(find.textContaining('Non téléchargé'), findsNothing);
    expect(find.textContaining('Deuxième téléchargement'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Démarrer'));
    await tester.pumpAndSettle();
    expect(opened?.streamUrl, file.path);
    expect(opened?.isLocalFile, true);
    expect(opened?.series?.id, 'serie');
    expect(opened?.episode?.id, 'episode');
    router.pop();
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EpisodeDetailScreen)),
    );
    container.read(filterState.notifier).state = ContentFilter(
      hiddenContentIds: const {},
      hideAdultContent: false,
      hideViolentContent: true,
    );
    opened = null;
    await tester.pump();
    await tester.tap(find.text('Démarrer'));
    await tester.pumpAndSettle();
    expect(opened, isNull);
  });

  testWidgets('hidden categories do not expose downloads', (tester) async {
    final visible = _task(_movie('Visible', categoryId: 'visible'));
    final hidden = _task(_movie('Masqué', categoryId: 'hidden'));
    final unknown = _task(_movie('Ancien'), snapshot: false);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => null),
        contentFilterProvider.overrideWith((ref) => const ContentFilter.none()),
        vodCategoryFilterProvider.overrideWith(_HiddenCategoryFilter.new),
      ],
      child: MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: DownloadList(tasks: [visible, hidden, unknown])),
      ),
    ),);
    expect(find.text('Visible'), findsOneWidget);
    expect(find.text('Masqué'), findsNothing);
    expect(find.text('Ancien'), findsNothing);
  });

  testWidgets('series filtering uses catalog source rather than sparse detail',
      (tester) async {
    final episode = Episode(
      id: 'episode',
      title: 'Épisode',
      season: 1,
      episodeNumber: 1,
      streamId: 'episode',
    );
    Series makeSeries(String description) => Series(
          id: 'serie',
          title: 'Série',
          description: description,
          coverUrl: '',
          year: 0,
          genre: '',
          director: '',
          rating: 0,
          pegi: '',
          episodes: [episode],
        );
    DownloadTask makeTask(String name, Series? source) => DownloadTask(
          id: name,
          mediaItemId: episode.id,
          title: name,
          streamUrl: 'https://example.test/episode',
          contentType: 'series',
          seriesId: 'serie',
          createdAt: DateTime(2026),
          metadataSnapshot: DownloadEpisodeSnapshot(
            series: makeSeries(''),
            catalogSeries: source,
            episode: episode,
          ).encode(),
        );
    final unsafe = makeTask('Bloqué', makeSeries('Une scène de violence'));
    final unknown = makeTask('Inconnu', null);
    final safe = makeTask('Autorisé', makeSeries('Une famille'));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        preferencesProvider.overrideWithBuild((ref, notifier) => const UserPreferences()),
        activeSubscriptionProvider.overrideWith((ref) => null),
        contentFilterProvider.overrideWith((ref) => ContentFilter(
              hiddenContentIds: const {},
              hideAdultContent: false,
              hideViolentContent: true,
            ),),
      ],
      child: MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: DownloadList(tasks: [unsafe, unknown, safe])),
      ),
    ),);
    expect(find.text('Bloqué'), findsNothing);
    expect(find.text('Inconnu'), findsNothing);
    expect(find.text('Autorisé'), findsOneWidget);
  });
}
