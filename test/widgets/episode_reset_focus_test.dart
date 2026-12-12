import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/media_action_button.dart';
import 'package:orbit_3d_flutter/features/player/player_route_data.dart';
import 'package:orbit_3d_flutter/features/series/episode_detail_screen.dart';
import 'package:orbit_3d_flutter/features/series/series_detail_screen.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/models/watched_episode.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';
import 'package:orbit_3d_flutter/services/watched_episodes_service.dart';

class _WatchedService extends WatchedEpisodesService {
  @override
  Future<List<WatchedEpisodeEntry>> loadForProfile(String profileId) async =>
      [];
}

class _Progress extends PlaybackProgressService {
  bool cleared = false;

  @override
  PlaybackProgress? get(String id) => cleared
      ? null
      : const PlaybackProgress(
          positionMs: 850000,
          durationMs: 900000,
          updatedAt: 0,
        );

  @override
  Future<void> clear(String id) async {
    cleared = true;
    notifyListeners();
  }
}

class _MutableProgress extends PlaybackProgressService {
  PlaybackProgress? progress;

  @override
  PlaybackProgress? get(String id) => progress;

  void updateProgress() {
    progress = const PlaybackProgress(
      positionMs: 120000,
      durationMs: 900000,
      updatedAt: 0,
    );
    notifyListeners();
  }
}

void main() {
  for (final timing in ['existing', 'before', 'after']) {
    testWidgets('episode resume is active and focused on return: $timing',
        (tester) async {
      final progress = _MutableProgress();
      if (timing == 'existing') progress.updateProgress();
      final episode = Episode(
        id: 'episode',
        title: 'Départ',
        season: 1,
        episodeNumber: 1,
        streamUrl: 'https://example.test/episode.mp4',
      );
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
        episodes: [episode],
      );
      PlayerRouteData? opened;
      final router = GoRouter(routes: [
        GoRoute(
          path: '/',
          builder: (_, __) =>
              EpisodeDetailScreen(series: series, episode: episode),
        ),
        GoRoute(
          path: '/player',
          builder: (_, state) {
            opened = state.extra as PlayerRouteData;
            return const Scaffold(body: Text('Player'));
          },
        ),
      ],);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentProfileProvider.overrideWithBuild((ref, notifier) => null),
          favoritesProvider.overrideWithBuild((ref, notifier) => {}),
          playbackProgressServiceProvider.overrideWith((ref) => progress),
          downloadTasksStreamProvider.overrideWith((ref) => const AsyncData([])),
        ],
        child: MaterialApp.router(
          locale: const Locale('fr'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),);
      await tester.pumpAndSettle();
      if (timing == 'existing') {
        expect(Focus.of(tester.element(find.text('Reprendre'))).hasPrimaryFocus,
            isTrue,);
      }
      await tester.tap(find.text('Démarrer'));
      await tester.pumpAndSettle();
      expect(find.text('Player'), findsOneWidget);
      if (timing == 'before') progress.updateProgress();
      router.pop();
      await tester.pumpAndSettle();
      if (timing == 'after') {
        progress.updateProgress();
        await tester.pumpAndSettle();
      }
      expect(
        tester
            .widget<MediaActionButton>(
                find.widgetWithText(MediaActionButton, 'Reprendre'),)
            .onPressed,
        isNotNull,
      );
      expect(Focus.of(tester.element(find.text('Reprendre'))).hasPrimaryFocus,
          isTrue,);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(opened?.initialPositionMs, 120000);
    });
  }

  testWidgets('long press opens reset with navigable TV buttons',
      (tester) async {
    final progress = _Progress();
    final profile = UserProfile(
      id: 'profile',
      firstName: 'Test',
      dateOfBirth: DateTime(2000),
      gender: 'male',
      favoriteGenres: const [],
    );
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
      episodes: [
        Episode(
          id: 'episode',
          title: 'Départ',
          season: 1,
          episodeNumber: 1,
          streamUrl: '',
        ),
      ],
    );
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
          seriesDetailProvider(series)
              .overrideWith((ref) async => SeriesDetail.fromSeries(series)),
          playbackProgressServiceProvider.overrideWith((ref) => progress),
          watchedEpisodesServiceProvider.overrideWithValue(_WatchedService()),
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
    final episode = find.textContaining('Départ');
    await tester.scrollUntilVisible(
      episode,
      400,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    void focusEpisode() {
      final tile = find
          .ancestor(
            of: find.byTooltip('Marquer comme non vu'),
            matching: find.byType(TvFocus),
          )
          .first;
      final focusChild = find
          .descendant(of: tile, matching: find.byType(AnimatedBuilder))
          .first;
      Focus.of(tester.element(focusChild)).requestFocus();
    }

    focusEpisode();
    await tester.pumpAndSettle();

    Future<void> openDialog() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text("Réinitialiser l'épisode ?"), findsOneWidget);
    }

    await openDialog();
    expect(Focus.of(tester.element(find.text('Annuler'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
        Focus.of(tester.element(find.text('Réinitialiser'))).hasFocus, isTrue,);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Annuler'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(progress.cleared, isFalse);

    focusEpisode();
    await tester.pumpAndSettle();
    await openDialog();
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(progress.cleared, isFalse);

    focusEpisode();
    await tester.pumpAndSettle();
    await openDialog();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(progress.cleared, isTrue);
    expect(find.text("Réinitialiser l'épisode ?"), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
