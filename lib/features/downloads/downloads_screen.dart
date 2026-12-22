import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/utils/app_log.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/models/movie.dart';
import 'package:orbit_3d_flutter/models/movie_detail.dart';
import 'package:orbit_3d_flutter/features/downloads/download_access.dart';
import 'package:orbit_3d_flutter/features/downloads/download_file.dart';
import 'package:orbit_3d_flutter/features/player/player_route_data.dart';
import 'package:orbit_3d_flutter/features/profile/pin_pad_screen.dart';
import 'package:orbit_3d_flutter/providers/content_filter_provider.dart';
import 'package:orbit_3d_flutter/providers/core_providers.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/providers/download_providers.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/download_manager.dart';
import 'package:orbit_3d_flutter/services/download_snapshot.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';

/// Écran de gestion des téléchargements hors-ligne.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final tasks = ref.watch(downloadTasksStreamProvider);
    final activeCount = tasks.value?.where((task) => task.isActive).length ?? 0;

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => context.pop(),
              )
            : null,
        title: Text(l.downloads),
        actions: [
          if (activeCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Chip(
                  label: Text(l.activeCountOngoing(activeCount)),
                  avatar: Icon(
                    Icons.download_for_offline,
                    size: 16,
                    color: scheme.onPrimaryContainer,
                  ),
                  backgroundColor: scheme.primaryContainer,
                  labelStyle: TextStyle(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: tasks.when(
        loading: () => const Center(child: OrbitDelayedLoadingIndicator()),
        error: (error, _) =>
            Center(child: Text(l.downloadFailed(error.toString()))),
        data: (tasks) {
          if (tasks.isEmpty) {
            return EmptyState(
              icon: Icons.download_for_offline_outlined,
              title: l.noDownloads,
              message: l.downloadsEmptyHint,
              action: TextButton.icon(
                onPressed: () => context.go('/home'),
                icon: const Icon(Icons.explore),
                label: Text(l.explore),
              ),
            );
          }

          return DownloadList(tasks: tasks);
        },
      ),
    );
  }
}

/// Rang d'affichage d'un statut : actifs d'abord, puis terminés, puis échoués.
///
/// Exposée pour que l'écran « Mes contenus » trie ses sections de la même
/// façon, sans dupliquer une règle qui n'a de sens qu'à un endroit.
int downloadStatusOrder(DownloadStatus status) {
  switch (status) {
    case DownloadStatus.downloading:
    case DownloadStatus.preparing:
      return 0;
    case DownloadStatus.queued:
      return 1;
    case DownloadStatus.paused:
      return 2;
    case DownloadStatus.completed:
      return 3;
    case DownloadStatus.failed:
      return 4;
    case DownloadStatus.cancelled:
      return 5;
  }
}

/// Téléchargements masqués déjà journalisés (une ligne par tâche et raison).
final Set<String> _loggedHidden = <String>{};

/// Liste de téléchargements, filtrable par l'appelant.
///
/// Extraite de l'écran pour être réutilisée telle quelle par « Mes contenus » :
/// `DownloadTile` exige six callbacks, dont l'ouverture du contenu, qui
/// reposait sur du code privé. Dupliquer cette logique aurait produit deux
/// listes qui divergent au premier correctif.
class DownloadList extends ConsumerWidget {
  const DownloadList({super.key, required this.tasks, this.onDelete});

  final List<DownloadTask> tasks;

  /// Suppression effective, injectable pour les tests. Par défaut : le
  /// gestionnaire de téléchargements.
  final Future<void> Function(String taskId)? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = DownloadManager();
    Future<void> deleteTask(DownloadTask task) async {
      await confirmDeleteDownload(
        context,
        task,
        onDelete ?? manager.delete,
      );
    }

    final filter = ref.watch(contentFilterProvider);
    final categories = ref.watch(vodCategoryFilterProvider);
    final visibleTasks = <DownloadTask>[];
    final hiddenTasks = <DownloadTask>[];
    for (final task in tasks) {
      final reason = downloadHiddenReason(task, filter, categories);
      if (reason == null) {
        visibleTasks.add(task);
      } else {
        hiddenTasks.add(task);
        if (_loggedHidden.add('${task.id}|$reason')) {
          logDiag(
            'DOWNLOADS hidden id=${task.id} type=${task.contentType} '
            'reason=$reason snapshot=${task.metadataSnapshot != null}',
          );
        }
      }
    }
    final hiddenCount = hiddenTasks.length;
    final sorted = visibleTasks
      ..sort((a, b) {
        final byStatus = downloadStatusOrder(a.status)
            .compareTo(downloadStatusOrder(b.status));
        if (byStatus != 0) return byStatus;
        return b.createdAt.compareTo(a.createdAt);
      });

    final active = sorted.where((t) => !t.isCompleted).toList();
    final done = sorted.where((t) => t.isCompleted).toList();

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: CustomScrollView(
        cacheExtent: 500, slivers: [
          if (hiddenCount > 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  children: [
                    Text(
                      AppLocalizations.of(context)
                          .downloadsHiddenByFilters(hiddenCount),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 8),
                    TvFocus(
                      // Quand rien n'est visible, c'est la seule cible de
                      // focus de la page.
                      autofocus: sorted.isEmpty,
                      onActivate: () => showHiddenDownloads(
                        context,
                        ref,
                        hiddenTasks,
                        onDelete ?? manager.delete,
                      ),
                      child: TextButton.icon(
                        onPressed: () => showHiddenDownloads(
                          context,
                          ref,
                          hiddenTasks,
                          onDelete ?? manager.delete,
                        ),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: Text(
                          AppLocalizations.of(context).showHiddenDownloads,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              done.isEmpty ? 16 : 0,
            ),
            sliver: SliverList.builder(
              itemCount: active.length,
              itemBuilder: (context, index) {
                final task = active[index];
                return TvFocus(
                  autofocus: index == 0,
                  focusScale: 1.02,
                  onActivate: () => openDownloadedContent(context, task),
                  child: DownloadTile(
                    task: task,
                    onPause: () => manager.pause(task.id),
                    onResume: () => manager.resume(task.id),
                    onCancel: () => manager.cancel(task.id),
                    onDelete: () => deleteTask(task),
                    onRetry: () => manager.retry(task.id),
                    onTap: () => openDownloadedContent(context, task),
                  ),
                );
              },
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid.builder(
              gridDelegate: mediaCardGridDelegate(
                context,
                childAspectRatio: 0.55,
              ),
              itemCount: done.length,
              itemBuilder: (context, index) {
                final task = done[index];
                return Column(
                  children: [
                    Expanded(
                      child: TvFocus(
                        autofocus: active.isEmpty && index == 0,
                        onActivate: () => openDownloadedContent(context, task),
                        onLongPress: () => deleteTask(task),
                        child: MediaCard(
                          titleOverlay: true,
                          focusable: false,
                          title: task.episodeTitle ?? task.title,
                          posterUrl: task.posterUrl ?? '',
                          year: 0,
                          genre: '',
                          rating: 0,
                          ageLabel: null,
                          fallbackIcon: Icons.movie_outlined,
                          onTap: () => openDownloadedContent(context, task),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _DeleteDownloadButton(
                      onPressed: () => deleteTask(task),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Icône de suppression placée sous la jaquette d'un téléchargement terminé.
///
/// C'est une cible de focus à part entière, juste sous la carte : Bas la
/// rejoint, Haut revient à la jaquette. L'ancienne icône, superposée à la
/// jaquette, était exclue du focus (`MediaCard.focusable: false`) : à la
/// télécommande ce n'était qu'un dessin, et seul l'appui long supprimait, sans
/// aucune confirmation.
class _DeleteDownloadButton extends StatefulWidget {
  const _DeleteDownloadButton({required this.onPressed});

  final Future<void> Function() onPressed;

  @override
  State<_DeleteDownloadButton> createState() => _DeleteDownloadButtonState();
}

class _DeleteDownloadButtonState extends State<_DeleteDownloadButton> {
  final _focusNode = FocusNode(debugLabel: 'deleteDownload');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _activate() async {
    await widget.onPressed();
    // Sans cela, la fermeture de la confirmation renvoyait le focus sur la
    // première carte de la grille au lieu de l'icône qui l'avait ouverte.
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context).deleteDownload;
    return TvFocus(
      focusNode: _focusNode,
      circular: true,
      focusScale: 1.15,
      onActivate: _activate,
      // Un seul nœud de focus : celui de `TvFocus`, qui dessine le halo. Celui
      // du bouton dupliquerait la cible et le halo.
      child: ExcludeFocus(
        child: IconButton(
          tooltip: label,
          icon: const Icon(Icons.delete_outline),
          iconSize: 22,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          color: Theme.of(context).colorScheme.error,
          onPressed: _activate,
        ),
      ),
    );
  }
}

/// Demande confirmation, puis supprime le téléchargement et son fichier.
///
/// Le focus initial est sur « Annuler » : un OK distrait ne détruit rien.
/// Renvoie `true` si le téléchargement a été supprimé.
Future<bool> confirmDeleteDownload(
  BuildContext context,
  DownloadTask task,
  Future<void> Function(String taskId) delete,
) async {
  final l = AppLocalizations.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l.deleteDownloadTitle),
      content: Text(l.deleteDownloadMessage(task.episodeTitle ?? task.title)),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          child: Text(l.deleteDownload),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  await delete(task.id);
  return true;
}

/// Affiche les téléchargements masqués par les catégories masquées (ou par un
/// ancien filtre de contenu), pour pouvoir les supprimer.
///
/// Les catégories masquées sont un choix de l'utilisateur : aucun code n'est
/// demandé. Seuls les anciens filtres de contenu (adulte, violence, titres
/// cachés), s'ils sont encore actifs sur le profil, redemandent le code du
/// profil quand il en a un : sans cela, ils cacheraient des titres que cette
/// fenêtre dévoilerait. Elle ne permet que la suppression, jamais l'ouverture
/// ni la lecture.
Future<void> showHiddenDownloads(
  BuildContext context,
  WidgetRef ref,
  List<DownloadTask> hidden,
  Future<void> Function(String taskId) delete,
) async {
  final profile = ref.read(currentProfileProvider);
  final restricted = !ref.read(contentFilterProvider).isPermissive;
  if (restricted && profile != null && profile.hasPin) {
    final verified = await context.push<bool>(
          '/profile/pin',
          extra: PinPadArgs.verify(profile),
        ) ==
        true;
    if (!verified || !context.mounted) return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _HiddenDownloadsDialog(tasks: hidden, delete: delete),
  );
}

class _HiddenDownloadsDialog extends StatefulWidget {
  const _HiddenDownloadsDialog({required this.tasks, required this.delete});

  final List<DownloadTask> tasks;
  final Future<void> Function(String taskId) delete;

  @override
  State<_HiddenDownloadsDialog> createState() => _HiddenDownloadsDialogState();
}

class _HiddenDownloadsDialogState extends State<_HiddenDownloadsDialog> {
  late final List<DownloadTask> _items = [...widget.tasks];

  Future<void> _deleteOne(DownloadTask task) async {
    final deleted = await confirmDeleteDownload(context, task, widget.delete);
    if (!deleted || !mounted) return;
    setState(() => _items.remove(task));
    if (_items.isEmpty) Navigator.of(context).pop();
  }

  Future<void> _deleteAll() async {
    final l = AppLocalizations.of(context);
    final count = _items.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l.deleteHiddenDownloadsConfirm(count)),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            child: Text(l.deleteAll),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    for (final task in [..._items]) {
      await widget.delete(task.id);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l.hiddenDownloadsTitle),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.hiddenDownloadsHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final task in _items)
                    Padding(
                      key: ValueKey(task.id),
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(
                            task.contentType == 'series'
                                ? Icons.tv_outlined
                                : Icons.movie_outlined,
                            size: 20,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              task.episodeTitle ?? task.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          _DeleteDownloadButton(
                            onPressed: () => _deleteOne(task),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.close),
        ),
        if (_items.length > 1)
          TextButton(
            onPressed: _deleteAll,
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            child: Text(l.deleteAll),
          ),
      ],
    );
  }
}

/// Ouvre la fiche conservée avec le fichier téléchargé.
void openDownloadedContent(BuildContext context, DownloadTask task) {
  final l = AppLocalizations.of(context);
  if (!canOpenDownloadedContent(context, task)) return;
  final snapshot = readDownloadSnapshot(task);
  switch (task.contentType) {
    case 'vod':
      final movie = Movie(
        id: task.mediaItemId,
        title: task.title,
        description: '',
        posterUrl: task.posterUrl ?? '',
        year: 0,
        genre: '',
        director: '',
        rating: 0,
        pegi: '',
        streamId: task.streamUrl,
      );
      final details = snapshot is DownloadMovieSnapshot
          ? snapshot
          : DownloadMovieSnapshot(movie: movie, detail: MovieDetail.fromMovie(movie));
      if (snapshot == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.detailUnavailable)),
        );
      }
      context.push('/vod/detail', extra: (details, task));
    case 'series':
      if (snapshot is DownloadEpisodeSnapshot) {
        context.push('/episode/detail', extra: (snapshot, task));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.detailUnavailable)),
        );
      }
    // Aucun téléchargement Live ni Replay n'est possible : le gestionnaire
    // refuse les playlists HLS. Le cas reste traité pour ne pas rester muet si
    // un fichier direct se glisse dans la liste un jour.
    case 'live':
      context.go('/live');
    case 'replay':
      context.go('/replay');
    default:
      context.go('/home');
  }
}

/// Lance la lecture **directe** d'un fichier téléchargé (hors-ligne).
/// N'utilise pas le flux réseau — passe par le lecteur interne avec le chemin local.
void playDownloadedContent(BuildContext context, DownloadTask task) {
  if (!canOpenDownloadedContent(context, task)) return;
  if (!downloadedFileAvailable(context, task)) return;

  final ref = ProviderScope.containerOf(context, listen: false);
  final profileId = ref.read(currentProfileProvider)?.id ?? '';
  final isSeries = task.contentType == 'series';
  final snapshot = readDownloadSnapshot(task);
  context.push(
    '/player',
    extra: PlayerRouteData(
      streamUrl: task.localPath,
      title: task.title,
      isLocalFile: true,
      headers: task.headers,
      posterUrl: task.posterUrl,
      contentType: isSeries ? PlaybackContentType.series : PlaybackContentType.vod,
      progressId: PlaybackProgressService.idForProfile(
        profileId,
        '${isSeries ? 'episode' : 'movie'}-${task.mediaItemId}',
      ),
      series: snapshot is DownloadEpisodeSnapshot ? snapshot.series : null,
      episode: snapshot is DownloadEpisodeSnapshot ? snapshot.episode : null,
    ),
  );
}

/// Tuile d'un téléchargement avec progression et actions.
class DownloadTile extends ConsumerWidget {
  const DownloadTile({
    super.key,
    required this.task,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
    required this.onDelete,
    required this.onRetry,
    required this.onTap,
  });

  final DownloadTask task;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;
  final VoidCallback onDelete;
  final VoidCallback onRetry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        focusable: false,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Ligne principale: affiche + titre + statut
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: onTap,
                    borderRadius: BorderRadius.circular(8),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 60,
                            height: 90,
                            child: task.posterUrl != null &&
                                    task.posterUrl!.isNotEmpty
                                ? OrbitCachedImage(
                                    imageUrl: task.posterUrl!,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) =>
                                        _posterFallback(context),
                                  )
                                : _posterFallback(context),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                task.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              if (task.episodeTitle != null) ...[
                                Text(
                                  task.episodeTitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,),
                                ),
                                const SizedBox(height: 2),
                              ],
                              _StatusChip(status: task.status),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Actions principales
                _ActionButtons(
                  task: task,
                  onPause: onPause,
                  onResume: onResume,
                  onCancel: onCancel,
                ),
              ],
            ),
            if (task.isFailed && task.errorMessage?.isNotEmpty == true) ...[
              const SizedBox(height: 8),
              Text(
                task.errorMessage!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            // Barre de progression
            if (!task.isCompleted && !task.isFailed && !task.isCancelled) ...[
              const SizedBox(height: 12),
              _ProgressBar(
                progress: task.progress,
                isPaused: task.status == DownloadStatus.paused,
                // Taille inconnue (réponse sans Content-Length) ou préparation :
                // une barre à 0 % ressemble à un téléchargement à l'arrêt.
                indeterminate: (task.status == DownloadStatus.downloading ||
                        task.status == DownloadStatus.preparing) &&
                    task.progress.totalBytes <= 0,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    task.progress.formattedSpeed,
                    style: textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  Text(
                    task.progress.formattedRemaining,
                    style: textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ],
            // Actions secondaires pour terminés/échoués
            if (task.isCompleted || task.isFailed) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (task.isCompleted) ...[
                    TvFocus(
                      onActivate: () => playDownloadedContent(context, task),
                      child: FilledButton.icon(
                        onPressed: () => playDownloadedContent(context, task),
                        icon: const Icon(Icons.play_arrow, size: 18),
                        label: Text(l.play),
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (task.isFailed)
                    TvFocus(
                      onActivate: onRetry,
                      child: TextButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(l.retry),
                      ),
                    ),
                  TvFocus(
                    onActivate: onDelete,
                    child: TextButton.icon(
                      onPressed: onDelete,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(l.deleteDownload),
                      style: TextButton.styleFrom(foregroundColor: scheme.error),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _posterFallback(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(
        Icons.movie_outlined,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        size: 32,
      ),
    );
  }
}

/// Chip de statut coloré.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final DownloadStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);

    final (label, color, icon) = switch (status) {
      DownloadStatus.downloading => (
          l.downloadStatusDownloading,
          scheme.primary,
          Icons.download_for_offline
        ),
      DownloadStatus.preparing => (
          l.downloadStatusPreparing,
          scheme.primary,
          Icons.hourglass_top
        ),
      DownloadStatus.paused => (
          l.downloadStatusPaused,
          scheme.secondary,
          Icons.pause_circle
        ),
      DownloadStatus.completed => (
          l.downloadStatusCompleted,
          Colors.green,
          Icons.check_circle,
        ),
      DownloadStatus.failed => (
          l.downloadStatusFailed,
          scheme.error,
          Icons.error
        ),
      DownloadStatus.cancelled => (
          l.downloadStatusCancelled,
          scheme.outline,
          Icons.cancel,
        ),
      DownloadStatus.queued => (
          l.downloadStatusQueued,
          scheme.secondary,
          Icons.schedule,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Boutons d'action principaux.
class _ActionButtons extends StatelessWidget {
  const _ActionButtons({
    required this.task,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
  });

  final DownloadTask task;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);

    if (task.status == DownloadStatus.downloading) {
      return TvFocus(
        onActivate: onPause,
        child: IconButton(
          onPressed: onPause,
          icon: Icon(Icons.pause, color: scheme.primary),
          tooltip: l.pauseDownload,
        ),
      );
    } else if (task.status == DownloadStatus.paused) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TvFocus(
            onActivate: onResume,
            child: IconButton(
              onPressed: onResume,
              icon: Icon(Icons.play_arrow, color: scheme.primary),
              tooltip: l.resumeAction,
            ),
          ),
          TvFocus(
            onActivate: onCancel,
            child: IconButton(
              onPressed: onCancel,
              icon: Icon(Icons.cancel, color: scheme.error),
              tooltip: l.cancel,
            ),
          ),
        ],
      );
    } else if (task.status == DownloadStatus.queued ||
        task.status == DownloadStatus.preparing) {
      return TvFocus(
        onActivate: onCancel,
        child: IconButton(
          onPressed: onCancel,
          icon: Icon(Icons.cancel, color: scheme.error),
          tooltip: l.cancel,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Barre de progression animée.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.progress,
    this.isPaused = false,
    this.indeterminate = false,
  });

  final DownloadProgress progress;
  final bool isPaused;
  final bool indeterminate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = progress.fraction.clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: indeterminate ? null : fraction,
          backgroundColor: scheme.surfaceContainerHighest,
          valueColor: AlwaysStoppedAnimation<Color>(
            fraction >= 1.0
                ? Colors.green
                : (isPaused
                    ? Colors.orange
                    : Theme.of(context).colorScheme.primary),
          ),
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
        const SizedBox(height: 4),
        Text(
          indeterminate
              ? _formatBytes(progress.bytesDownloaded)
              : '${(fraction * 100).toStringAsFixed(1)}% • ${_formatBytes(progress.bytesDownloaded)} / ${_formatBytes(progress.totalBytes)}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}
