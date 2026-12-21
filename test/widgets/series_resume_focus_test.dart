import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/features/series/series_detail_screen.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/cast.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/models/watched_episode.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';
import 'package:orbit_3d_flutter/services/watched_episodes_service.dart';

class _WatchedService extends WatchedEpisodesService {
  _WatchedService(this.entries);

  final List<WatchedEpisodeEntry> entries;

  @override
  Future<List<WatchedEpisodeEntry>> loadForProfile(String profileId) async =>
      entries.where((entry) => entry.profileId == profileId).toList();
}

class _Progress extends PlaybackProgressService {
  _Progress(this.entries);

  final Map<String, PlaybackProgress> entries;

  @override
  PlaybackProgress? get(String id) => entries[id];
}

void main() {
  testWidgets('focuses the in-progress episode in its season', (tester) async {
    final episodes = [
      _episode('s2e2', 2, 2),
      _episode('s1e1', 1, 1),
      _episode('s2e1', 2, 1),
    ];
    await _openSeriesDetail(
      tester,
      episodes,
      progress: {
        's2e1': _progress(850000),
        's2e2': _progress(180000),
      },
    );

    expect(find.text('Saison 2'), findsOneWidget);
    _expectFocusedEpisode(tester, 'S02E02');
  });

  testWidgets('focuses the next season after the last episode is watched',
      (tester) async {
    final episodes = [
      _episode('s2e1', 2, 1),
      _episode('s1e2', 1, 2),
      _episode('s1e1', 1, 1),
    ];
    await _openSeriesDetail(
      tester,
      episodes,
      watched: [_watchedEpisode(episodes[1])],
    );

    expect(find.text('Saison 2'), findsOneWidget);
    _expectFocusedEpisode(tester, 'S02E01');
  });

  testWidgets('without history focuses the first episode of the first season',
      (tester) async {
    await _openSeriesDetail(
      tester,
      [
        _episode('s1e1', 1, 1),
        _episode('s2e2', 2, 2),
        _episode('s2e1', 2, 1),
      ],
    );

    expect(find.text('Saison 1'), findsWidgets);
    _expectFocusedEpisode(tester, 'S01E01');
  });

  testWidgets(
      'guest stars at the bottom never steal the initial focus; no app bar',
      (tester) async {
    await _openSeriesDetail(
      tester,
      [_episode('s1e1', 1, 1), _episode('s1e2', 1, 2)],
      guests: {
        1: [
          Actor(id: 'g1', name: 'Invitée', character: '', profilePath: ''),
        ],
      },
    );

    expect(find.text('Invitée'), findsOneWidget);
    _expectFocusedEpisode(tester, 'S01E01');
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(FavoriteToggle), findsOneWidget);
  });
}

Episode _episode(String id, int season, int number) => Episode(
      id: id,
      title: 'Episode $id',
      season: season,
      episodeNumber: number,
      streamUrl: 'https://example.test/$id',
    );

PlaybackProgress _progress(int positionMs) => PlaybackProgress(
      positionMs: positionMs,
      durationMs: 900000,
      updatedAt: positionMs,
    );

WatchedEpisodeEntry _watchedEpisode(Episode episode) => WatchedEpisodeEntry(
      profileId: 'profile',
      seriesId: 'series',
      seriesTitle: 'Série',
      episodeId: episode.id,
      episodeTitle: episode.title,
      season: episode.season,
      episodeNumber: episode.episodeNumber,
      watchedAt: DateTime(2026),
    );

Future<void> _openSeriesDetail(
  WidgetTester tester,
  List<Episode> episodes, {
  Map<String, PlaybackProgress> progress = const {},
  List<WatchedEpisodeEntry> watched = const [],
  Map<int, List<Actor>> guests = const {},
}) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final series = Series(
    id: 'series',
    title: 'Série',
    description: '',
    coverUrl: '',
    year: 2020,
    genre: '',
    director: '',
    rating: 0,
    pegi: '',
    episodes: episodes,
  );
  final profile = UserProfile(
    id: 'profile',
    firstName: 'Test',
    dateOfBirth: DateTime(2000),
    gender: 'male',
    favoriteGenres: const [],
  );
  final progressById = {
    for (final entry in progress.entries)
      PlaybackProgressService.idForProfile(
        'profile',
        'episode-${entry.key}',
      ): entry.value,
  };
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const SeriesDetailScreen(seriesId: 'series'),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentProfileProvider.overrideWithBuild((ref, notifier) => profile),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        seriesInfoProvider('series').overrideWith((ref) async => series),
        seriesDetailProvider(series).overrideWith(
          (ref) async => SeriesDetail.fromSeries(series)
              .copyWith(guestStarsPerSeason: guests),
        ),
        playbackProgressServiceProvider
            .overrideWith((ref) => _Progress(progressById)),
        watchedEpisodesServiceProvider
            .overrideWithValue(_WatchedService(watched)),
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
}

void _expectFocusedEpisode(WidgetTester tester, String episodeNumber) {
  final tile = find
      .ancestor(
        of: find.text(episodeNumber).last,
        matching: find.byType(TvFocus),
      )
      .first;
  final animatedChild =
      find.descendant(of: tile, matching: find.byType(AnimatedBuilder)).first;
  expect(Focus.of(tester.element(animatedChild)).hasPrimaryFocus, isTrue);
}
