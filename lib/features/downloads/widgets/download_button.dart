import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/models/series.dart';
import 'package:orbit_3d_flutter/models/series_detail.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';

/// Bouton de téléchargement hors-ligne pour un média VOD/série.
///
/// Réactif : indique l'état existant (queued/downloading/completed) pour ce
/// `mediaItemId` et permet de créer la tâche si elle n'existe pas encore.
class DownloadButton extends ConsumerStatefulWidget {
  const DownloadButton({
    super.key,
    required this.mediaItemId,
    required this.title,
    required this.streamUrl,
    this.posterUrl,
    this.contentType = 'vod',
    this.compact = false,
    this.movie,
    this.series,
    this.episode,
  });

  final String mediaItemId;
  final String title;
  final String streamUrl;
  final String? posterUrl;
  final String contentType;
  final bool compact;
  final Movie? movie;
  final Series? series;
  final Episode? episode;

  @override
  ConsumerState<DownloadButton> createState() => _DownloadButtonState();
}

class _DownloadButtonState extends ConsumerState<DownloadButton> {
  bool _busy = false;

  Future<void> _handleDownload() async {
    if (mounted && _busy) return;
    setState(() => _busy = true);
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final subscription = ref.read(activeSubscriptionProvider);
    final subscriptionId = subscription?.id;
    final movie = widget.movie;
    final result = await safeAsync<void>(
      () async {
        if (subscriptionId == null || subscriptionId.isEmpty) {
          throw StateError(l.subscriptionNoActive);
        }
        final manager = ref.read(downloadManagerProvider);
        await manager.init();
        if (!mounted ||
            ref.read(activeSubscriptionProvider)?.id != subscriptionId) {
          throw StateError('Abonnement modifié pendant le téléchargement');
        }
        String? metadataSnapshot;
        var incompleteSnapshot = false;
        if (movie != null) {
          var source = movie;
          if (source.isCatalogSummary) {
            if (subscription?.type == SubscriptionType.m3u) {
              final items = await ref.read(moviesProvider.future);
              source = items.where((item) => item.id == movie.id).firstOrNull ??
                  movie;
            } else {
              final api = ref.read(apiServiceProvider);
              final catalog = ref.read(detailCatalogDbProvider);
              try {
                final key = await api.resolveSubscriptionCacheKey();
                if (key != null) {
                  source = await catalog.fullMovie(key, movie.id) ?? movie;
                }
              } catch (error) {
                LoggerService.instance.warning(
                  'Fiche film locale indisponible : ${error.runtimeType}',
                  tag: 'downloads',
                );
              }
            }
            incompleteSnapshot = source.isCatalogSummary;
          }
          if (!mounted ||
              ref.read(activeSubscriptionProvider)?.id != subscriptionId) {
            throw StateError('Abonnement modifié pendant le téléchargement');
          }
          MovieDetail detail;
          try {
            detail = await ref.read(movieDetailProvider(movie).future);
          } catch (error) {
            LoggerService.instance.warning(
              'Fiche film enrichie indisponible : ${error.runtimeType}',
              tag: 'downloads',
            );
            detail = MovieDetail.fromMovie(source);
            incompleteSnapshot = true;
          }
          metadataSnapshot =
              DownloadMovieSnapshot(movie: source, detail: detail).encode();
        } else if (widget.series case final series?) {
          final episode = widget.episode;
          if (episode == null) throw StateError('Épisode manquant');
          Series? catalogSeries;
          if (subscription?.type == SubscriptionType.xtream) {
            final api = ref.read(apiServiceProvider);
            final catalog = ref.read(detailCatalogDbProvider);
            try {
              final key = await api.resolveSubscriptionCacheKey();
              if (key != null) {
                catalogSeries = await catalog.fullSeries(key, series.id);
              }
            } catch (error) {
              LoggerService.instance.warning(
                'Fiche série locale indisponible : ${error.runtimeType}',
                tag: 'downloads',
              );
            }
            if (!mounted ||
                ref.read(activeSubscriptionProvider)?.id != subscriptionId) {
              throw StateError('Abonnement modifié pendant le téléchargement');
            }
          } else if (subscription?.type == SubscriptionType.m3u) {
            final items = ref.read(m3uPlaylistProvider).value?.series;
            if (items != null) {
              for (final item in items) {
                if (item.id == series.id) {
                  catalogSeries = item;
                  break;
                }
              }
            }
          }
          if (!mounted ||
              ref.read(activeSubscriptionProvider)?.id != subscriptionId) {
            throw StateError('Abonnement modifié pendant le téléchargement');
          }
          incompleteSnapshot = catalogSeries == null;
          SeriesDetail detail;
          try {
            detail = await ref.read(seriesDetailProvider(series).future);
          } catch (error) {
            LoggerService.instance.warning(
              'Fiche série enrichie indisponible : ${error.runtimeType}',
              tag: 'downloads',
            );
            detail = SeriesDetail.fromSeries(series);
            incompleteSnapshot = true;
          }
          metadataSnapshot = DownloadEpisodeSnapshot(
            series: series,
            episode: episode,
            detail: detail,
            catalogSeries: catalogSeries,
          ).encode();
        }
        if (!mounted ||
            ref.read(activeSubscriptionProvider)?.id != subscriptionId) {
          throw StateError('Abonnement modifié pendant le téléchargement');
        }
        await manager.createTask(
          mediaItemId: widget.mediaItemId,
          title: widget.title,
          streamUrl: widget.streamUrl,
          posterUrl: widget.posterUrl,
          contentType: widget.contentType,
          subscriptionId: subscriptionId,
          metadataSnapshot: metadataSnapshot,
          seriesId: widget.series?.id,
          seasonNumber: widget.episode?.season,
          episodeNumber: widget.episode?.episodeNumber,
          episodeTitle: widget.episode?.title,
        );
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              incompleteSnapshot
                  ? '${l.downloadAdded(widget.title)} — ${l.detailUnavailable}'
                  : l.downloadAdded(widget.title),
            ),
            duration: const Duration(milliseconds: 1500),
          ),
        );
      },
      context: 'DownloadButton.handleDownload',
    );
    if (result.isFailure) {
      final error = result.errorOrNull!.originalError ?? result.errorOrNull!;
      // La trace est indispensable : « The box "downloads" is already open »
      // ne dit pas QUI tente de l'ouvrir. Trois points d'ouverture existent
      // dans l'application, et deviner lequel a déjà coûté deux correctifs à
      // l'aveugle — le premier parce que la cause était une course, le second
      // parce qu'on lisait le mauvais appel de la bibliothèque.
      LoggerService.instance.error(
        'Téléchargement refusé pour « ${widget.title} » : $error',
        error: error,
        stackTrace: result.errorOrNull!.stackTrace,
      );
      messenger.showSnackBar(
        SnackBar(content: Text(l.downloadFailed(error.toString()))),
      );
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);

    final tasks = ref.watch(downloadTasksStreamProvider).value;
    final related =
        tasks?.where((t) => t.mediaItemId == widget.mediaItemId).toList() ??
            const <DownloadTask>[];
    final active = related.isNotEmpty;
    final isDone = related.any((t) => t.status == DownloadStatus.completed);

    if (active) {
      return Tooltip(
        message: isDone ? l.downloadCompleted : l.downloadInProgress,
        child: IconButton(
          icon: Icon(
            isDone ? Icons.download_done : Icons.downloading,
            color: isDone ? Colors.green : scheme.primary,
          ),
          onPressed: null,
        ),
      );
    }

    return Tooltip(
      message: l.downloadOffline,
      child: _busy
          ? const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : IconButton(
              icon: const Icon(Icons.download_outlined),
              onPressed: _handleDownload,
            ),
    );
  }
}
