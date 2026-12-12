import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/features/downloads/widgets/download_button.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/models/m3u_playlist.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/download_manager.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';

class _DownloadManager implements DownloadManager {
  DownloadTask? created;

  @override
  Future<void> init() async {}

  @override
  Future<DownloadTask> createTask({
    required String mediaItemId,
    required String title,
    required String streamUrl,
    String? posterUrl,
    String? drmToken,
    required String contentType,
    String? subscriptionId,
    String? seriesId,
    int? seasonNumber,
    int? episodeNumber,
    String? episodeTitle,
    String? metadataSnapshot,
    Map<String, String>? headers,
  }) async {
    return created = DownloadTask(
      id: 'task',
      mediaItemId: mediaItemId,
      title: title,
      streamUrl: streamUrl,
      contentType: contentType,
      subscriptionId: subscriptionId,
      seriesId: seriesId,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      episodeTitle: episodeTitle,
      metadataSnapshot: metadataSnapshot,
      createdAt: DateTime(2026),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('M3U movie opened by id stores full offline metadata',
      (tester) async {
    final summary = Movie.fromStreamId('m');
    final full = summary.copyWith(
      title: 'Film M3U',
      description: 'Synopsis complet',
      streamId: 'https://example.test/film',
      isCatalogSummary: false,
    );
    final manager = _DownloadManager();
    final subscription = Subscription(
      id: 'sub',
      name: 'Test',
      type: SubscriptionType.m3u,
      createdAt: DateTime(2026),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        activeSubscriptionProvider.overrideWithValue(subscription),
        downloadManagerProvider.overrideWithValue(manager),
        downloadTasksStreamProvider.overrideWith((ref) => const AsyncData([])),
        moviesProvider.overrideWith((ref) async => [full]),
        movieDetailProvider(summary)
            .overrideWith((ref) async => MovieDetail.fromMovie(full)),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(
            mediaItemId: full.id,
            title: full.title,
            streamUrl: full.streamUrl,
            movie: summary,
          ),
        ),
      ),
    ),);
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    final snapshot = DownloadSnapshot.decode(manager.created!.metadataSnapshot!)
        as DownloadMovieSnapshot;
    expect(snapshot.movie.description, 'Synopsis complet');
    expect(snapshot.movie.isCatalogSummary, isFalse);
    expect(snapshot.detail.description, 'Synopsis complet');
  });

  testWidgets('failed enrichment keeps the source and warns the user',
      (tester) async {
    final movie = Movie(
      id: 'm',
      title: 'Film',
      description: 'Synopsis source',
      posterUrl: '',
      year: 2020,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      streamId: 'm',
    );
    final manager = _DownloadManager();
    final subscription = Subscription(
      id: 'sub',
      name: 'Test',
      type: SubscriptionType.m3u,
      createdAt: DateTime(2026),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        activeSubscriptionProvider.overrideWithValue(subscription),
        downloadManagerProvider.overrideWithValue(manager),
        downloadTasksStreamProvider.overrideWith((ref) => const AsyncData([])),
        movieDetailProvider(movie).overrideWith(
          (ref) async => throw StateError('offline'),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(
            mediaItemId: movie.id,
            title: movie.title,
            streamUrl: 'https://example.test/film',
            movie: movie,
          ),
        ),
      ),
    ),);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final snapshot = DownloadSnapshot.decode(manager.created!.metadataSnapshot!)
        as DownloadMovieSnapshot;
    expect(snapshot.detail.description, 'Synopsis source');
    expect(snapshot.movie.description, 'Synopsis source');
    expect(find.textContaining('Détail indisponible'), findsOneWidget);
  });

  testWidgets('subscription change during enrichment cancels creation',
      (tester) async {
    final movie = Movie(
      id: 'm',
      title: 'Film',
      description: '',
      posterUrl: '',
      year: 2020,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      streamId: 'm',
    );
    final manager = _DownloadManager();
    final subscription = Subscription(
      id: 'sub',
      name: 'Test',
      type: SubscriptionType.m3u,
      createdAt: DateTime(2026),
    );
    final subState = StateProvider<Subscription?>((ref) => subscription);
    final detail = Completer<MovieDetail>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        activeSubscriptionProvider.overrideWith((ref) => ref.watch(subState)),
        downloadManagerProvider.overrideWithValue(manager),
        downloadTasksStreamProvider.overrideWith((ref) => const AsyncData([])),
        movieDetailProvider(movie).overrideWith((ref) => detail.future),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(
            mediaItemId: movie.id,
            title: movie.title,
            streamUrl: 'https://example.test/film',
            movie: movie,
          ),
        ),
      ),
    ),);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DownloadButton)),
    );
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    container.read(subState.notifier).state = null;
    detail.complete(MovieDetail.fromMovie(movie));
    await tester.pumpAndSettle();
    expect(manager.created, isNull);
    expect(find.textContaining('Abonnement modifié'), findsOneWidget);
  });

  testWidgets('episode download persists source, enrichment and identity',
      (tester) async {
    final episode = Episode(
      id: 'e',
      title: 'Épisode',
      season: 2,
      episodeNumber: 3,
      streamId: 'https://example.test/episode',
    );
    final series = Series(
      id: 's',
      title: 'Série',
      description: 'Synopsis source',
      coverUrl: '',
      year: 2020,
      genre: '',
      director: '',
      rating: 0,
      pegi: '',
      episodes: [episode],
      categoryId: 'cat',
    );
    final manager = _DownloadManager();
    final subscription = Subscription(
      id: 'sub',
      name: 'Test',
      type: SubscriptionType.m3u,
      createdAt: DateTime(2026),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        activeSubscriptionProvider.overrideWithValue(subscription),
        downloadManagerProvider.overrideWithValue(manager),
        downloadTasksStreamProvider.overrideWith((ref) => const AsyncData([])),
        m3uPlaylistProvider.overrideWith((ref) async => M3uPlaylist(
              channels: const [],
              radios: const [],
              movies: const [],
              series: [series],
            ),),
        seriesDetailProvider(series).overrideWith(
          (ref) async =>
              SeriesDetail.fromSeries(series).copyWith(description: 'Enrichi'),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(
            mediaItemId: episode.id,
            title: episode.title,
            streamUrl: episode.streamUrl,
            contentType: 'series',
            series: series,
            episode: episode,
          ),
        ),
      ),
    ),);
    // Load the playlist before opening the episode, as in the actual flow.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DownloadButton)),
    );
    await tester.runAsync(() => container.read(m3uPlaylistProvider.future));
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    final task = manager.created!;
    expect(task.seriesId, 's');
    expect(task.seasonNumber, 2);
    expect(task.episodeNumber, 3);
    final snapshot = DownloadSnapshot.decode(task.metadataSnapshot!)
        as DownloadEpisodeSnapshot;
    expect(snapshot.catalogSeries?.categoryId, 'cat');
    expect(snapshot.detail?.description, 'Enrichi');
    expect(snapshot.episode.id, 'e');
  });
}
