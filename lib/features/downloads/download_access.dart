import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/providers/content_filter_provider.dart';
import 'package:orbit_3d_flutter/providers/subscription_provider.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';

DownloadSnapshot? readDownloadSnapshot(DownloadTask task) {
  final encoded = task.metadataSnapshot;
  if (encoded == null) return null;
  try {
    final snapshot = DownloadSnapshot.decode(encoded);
    if (snapshot is DownloadMovieSnapshot &&
        task.contentType == 'vod' &&
        snapshot.movie.id == task.mediaItemId &&
        snapshot.detail.id == task.mediaItemId) {
      return snapshot;
    }
    if (snapshot is DownloadEpisodeSnapshot &&
        task.contentType == 'series' &&
        snapshot.episode.id == task.mediaItemId &&
        snapshot.series.id == task.seriesId &&
        (snapshot.catalogSeries == null ||
            snapshot.catalogSeries!.id == snapshot.series.id) &&
        (snapshot.detail == null || snapshot.detail!.id == snapshot.series.id)) {
      return snapshot;
    }
    throw const FormatException('Fiche et téléchargement incohérents');
  } catch (error) {
    LoggerService.instance.warning(
      'Fiche téléchargée illisible : ${error.runtimeType}',
      tag: 'downloads',
    );
    return null;
  }
}

/// Raison pour laquelle un téléchargement n'est pas affiché, ou `null` s'il
/// l'est.
///
/// Règle volontaire : sans fiche complète, on ne peut pas prouver qu'un
/// téléchargement n'appartient pas à une catégorie masquée ni à un contenu
/// classé adulte/violent. Il est donc masqué dès qu'un de ces filtres est actif
/// (`unverifiable`). La liste affiche le nombre d'éléments masqués plutôt que
/// de rester vide sous un onglet annonçant « Téléchargements (2) ».
String? downloadHiddenReason(
  DownloadTask task,
  ContentFilter filter,
  VodCategoryFilter categories,
) {
  if (filter.hiddenContentIds.contains(task.mediaItemId) ||
      (task.seriesId != null &&
          filter.hiddenContentIds.contains(task.seriesId))) {
    return 'contentId';
  }
  final snapshot = readDownloadSnapshot(task);
  if (snapshot is DownloadMovieSnapshot) {
    if (categories.isVodHidden(snapshot.movie.categoryId)) return 'category';
    if (!filter.isPermissive && snapshot.movie.isCatalogSummary) {
      return 'unverifiable';
    }
    return filter.isHiddenMovie(snapshot.movie) ? 'parental' : null;
  }
  if (snapshot is DownloadEpisodeSnapshot) {
    final source = snapshot.catalogSeries;
    if (source == null) {
      return filter.isPermissive && categories.hiddenSeriesCategoryIds.isEmpty
          ? null
          : 'unverifiable';
    }
    if (categories.isSeriesHidden(source.categoryId)) return 'category';
    return filter.isHiddenSeries(source) ? 'parental' : null;
  }
  final hiddenCategories = task.contentType == 'series'
      ? categories.hiddenSeriesCategoryIds
      : categories.hiddenVodCategoryIds;
  final visible = hiddenCategories.isEmpty &&
      !filter.hideAdultContent &&
      !filter.hideViolentContent &&
      (task.contentType != 'series' ||
          task.seriesId != null ||
          filter.hiddenContentIds.isEmpty);
  return visible ? null : 'unverifiable';
}

bool isDownloadVisible(
  DownloadTask task,
  ContentFilter filter,
  VodCategoryFilter categories,
) =>
    downloadHiddenReason(task, filter, categories) == null;

bool canOpenDownloadedContent(BuildContext context, DownloadTask task) {
  final container = ProviderScope.containerOf(context, listen: false);
  final activeId = container.read(activeSubscriptionProvider)?.id;
  if ((task.subscriptionId == null || task.subscriptionId == activeId) &&
      isDownloadVisible(
    task,
    container.read(contentFilterProvider),
    container.read(vodCategoryFilterProvider),
  )) {
    return true;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(AppLocalizations.of(context).detailUnavailable)),
  );
  return false;
}
