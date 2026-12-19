import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

import 'package:orbit_3d_flutter/core/widgets/app_card.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_scope.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';

/// Panneau « Mémoire & Cache » intégré à l'onglet Réglages.
///
/// Chaque action est présentée comme une tuile sur fond de carte (AppCard),
/// dans le même style ergonomique TV que les autres réglages : icône,
/// libellé, sous-titre et bouton d'action à droite.
class MemorySettingsPanel extends ConsumerWidget {
  const MemorySettingsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final libraryManager = ref.read(mediaLibraryManagerProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline, color: scheme.primary),
              title: Text(
                l.memoryPanelTitle,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                l.memoryPanelHelp,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),

        // Option 1 : Vider les récemment regardés
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.history, color: scheme.primary),
              title: Text(
                l.memoryHistoryTitle,
                style: const TextStyle(fontSize: 14),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  l.memoryHistoryHelp,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ),
              trailing: OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline, size: 18),
                label: Text(l.memoryClear),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () async {
                  final profileId = ref.read(currentProfileProvider)?.id ?? '';
                  await libraryManager.clearRecentlyWatched();
                  await ref.read(historyServiceProvider).clearAll();
                  await ref
                      .read(recentlyWatchedProvider.notifier)
                      .clearForCurrentProfile();
                  await ref
                      .read(playbackProgressServiceProvider)
                      .clearForProfile(profileId);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l.playHistoryCleared)),
                    );
                  }
                },
              ),
            ),
          ),
        ),

        // Option 2 : Purge du cache des vignettes
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.image, color: scheme.primary),
              title: Text(
                l.memoryImagesTitle,
                style: const TextStyle(fontSize: 14),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  l.memoryImagesHelp,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ),
              trailing: OutlinedButton.icon(
                icon: const Icon(Icons.cleaning_services_rounded, size: 18),
                label: Text(l.memoryPurge),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () async {
                  PaintingBinding.instance.imageCache.clear();
                  PaintingBinding.instance.imageCache.clearLiveImages();
                  // Favoris et téléchargements d'un abonnement inconnu
                  // restent invisibles mais encombrent les grilles.
                  final validIds = ref
                      .read(subscriptionsProvider)
                      .map((s) => s.id)
                      .where((id) => id.isNotEmpty)
                      .toSet();
                  await ref
                      .read(favoritesServiceProvider)
                      .purgeOrphans(validIds);
                  await ref.read(downloadManagerProvider).purgeOrphans(validIds);
                  ref.invalidate(favoritesProvider);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l.coverCacheCleared)),
                  );
                },
              ),
            ),
          ),
        ),
        // Option 3 : catalogue local films & séries (peut peser plusieurs Go
        // s'il a accumulé des restes de mises à jour interrompues).
        const _CatalogStorageTile(),
      ],
    );
  }
}

class _CatalogStorageTile extends ConsumerStatefulWidget {
  const _CatalogStorageTile();

  @override
  ConsumerState<_CatalogStorageTile> createState() =>
      _CatalogStorageTileState();
}

class _CatalogStorageTileState extends ConsumerState<_CatalogStorageTile> {
  late Future<int> _size = CatalogDb.instance.sizeOnDisk();

  String _format(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} Go';
    }
    return '${(bytes / (1024 * 1024)).round()} Mo';
  }

  Future<void> _clear() async {
    final l = AppLocalizations.of(context);
    final size = _format(await _size);
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => DpadScope(
        child: AlertDialog(
          title: Text(l.memoryCatalogTitle),
          content: Text(l.memoryCatalogHelp(size)),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l.memoryClear),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await CatalogDb.instance.reset();
    ref.invalidate(moviesProvider);
    ref.invalidate(seriesProvider);
    if (!mounted) return;
    setState(() => _size = CatalogDb.instance.sizeOnDisk());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l.memoryCatalogCleared)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: FutureBuilder<int>(
          future: _size,
          builder: (context, snapshot) {
            final size = snapshot.hasData ? _format(snapshot.data!) : '…';
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.storage_rounded, color: scheme.primary),
              title: Text(
                l.memoryCatalogTitle,
                style: const TextStyle(fontSize: 14),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  l.memoryCatalogHelp(size),
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ),
              trailing: OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline, size: 18),
                label: Text(l.memoryClear),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _clear,
              ),
            );
          },
        ),
      ),
    );
  }
}
