import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/utils/device_type.dart';
import 'package:orbit_3d_flutter/core/widgets/media_card.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/features/live_tv/widgets/channel_grid_card.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/catalog_preview_cache.dart';

/// Sections qui disposent d'un aperçu instantané.
enum CatalogPreviewKind { live, vod, series }

final catalogPreviewProvider = FutureProvider.autoDispose
    .family<List<CatalogPreviewItem>, CatalogPreviewKind>((ref, kind) async {
  final subscriptionId = ref.watch(activeSubscriptionProvider)?.id;
  if (subscriptionId == null || subscriptionId.isEmpty) return const [];
  return CatalogPreviewCache.instance.read(kind.name, subscriptionId);
});

/// Enregistre l'aperçu de la section active (remplace le précédent).
void saveCatalogPreview(
  WidgetRef ref,
  CatalogPreviewKind kind,
  List<CatalogPreviewItem> items,
) {
  final subscriptionId = ref.read(activeSubscriptionProvider)?.id;
  if (subscriptionId == null || subscriptionId.isEmpty || items.isEmpty) {
    return;
  }
  CatalogPreviewCache.instance.replace(kind.name, subscriptionId, items);
}

/// Remplace l'indicateur de chargement : affiche les derniers posters connus
/// (non interactifs) tant que le catalogue n'est pas prêt.
class CatalogPreviewLoading extends ConsumerWidget {
  const CatalogPreviewLoading({
    super.key,
    required this.kind,
    required this.message,
  });

  final CatalogPreviewKind kind;
  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(catalogPreviewProvider(kind)).value;
    if (items == null || items.isEmpty) {
      return LoadingState(message: message);
    }
    final live = kind == CatalogPreviewKind.live;
    return Stack(
      children: [
        ExcludeFocus(
          child: IgnorePointer(
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              padding: live
                  ? channelGridPadding
                  : EdgeInsets.fromLTRB(
                      context.screenPadding,
                      16,
                      context.screenPadding,
                      16,
                    ),
              gridDelegate: live
                  ? channelGridDelegate(isTv: context.isTv)
                  : mediaCardGridDelegate(context, childAspectRatio: 0.55),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                if (live) {
                  return ChannelGridCard(
                    name: item.title,
                    logoUrl: item.imageUrl,
                    badgeNumber: item.number,
                    onTap: () {},
                  );
                }
                return MediaCard(
                  titleOverlay: true,
                  focusable: false,
                  title: item.title,
                  posterUrl: item.imageUrl,
                  year: 0,
                  genre: '',
                  rating: 0,
                  ageLabel: null,
                  fallbackIcon: kind == CatalogPreviewKind.series
                      ? Icons.tv
                      : Icons.movie_outlined,
                  onTap: () {},
                );
              },
            ),
          ),
        ),
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: LinearProgressIndicator(minHeight: 2),
        ),
      ],
    );
  }
}
