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

bool isDownloadVisible(
  DownloadTask task,
  ContentFilter filter,
  VodCategoryFilter categories,
) {
  if (filter.hiddenContentIds.contains(task.mediaItemId) ||
      (task.seriesId != null &&
          filter.hiddenContentIds.contains(task.seriesId))) {
    return false;
  }
  final snapshot = readDownloadSnapshot(task);
  if (snapshot is DownloadMovieSnapshot) {
    return !categories.isVodHidden(snapshot.movie.categoryId) &&
        (filter.isPermissive || !snapshot.movie.isCatalogSummary) &&
        !filter.isHiddenMovie(snapshot.movie);
  }
  if (snapshot is DownloadEpisodeSnapshot) {
    final source = snapshot.catalogSeries;
    if (source == null) {
      return filter.isPermissive && categories.hiddenSeriesCategoryIds.isEmpty;
    }
    return !categories.isSeriesHidden(source.categoryId) &&
        !filter.isHiddenSeries(source);
  }
  final hiddenCategories = task.contentType == 'series'
      ? categories.hiddenSeriesCategoryIds
      : categories.hiddenVodCategoryIds;
  return hiddenCategories.isEmpty &&
      !filter.hideAdultContent &&
      !filter.hideViolentContent &&
      (task.contentType != 'series' ||
          task.seriesId != null ||
          filter.hiddenContentIds.isEmpty);
}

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
