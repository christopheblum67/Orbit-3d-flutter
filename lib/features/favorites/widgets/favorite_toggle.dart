import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';

const Color _favoriteActive = Color(0xFFFF5252);

/// Cœur favori permanent et réactif (à la concurrence).
///
/// Lecture : [favoritesProvider] (état réactif partagé). Écriture :
/// toggle via le notifier (Hive + état synchronisés).
class FavoriteToggle extends ConsumerWidget {
  const FavoriteToggle({
    super.key,
    required this.entry,
    this.showMessage = true,
    this.overlay = false,
    this.focusable = true,
  });

  /// [overlay] = variante en fondu sur un poster (cartes MediaCard) :
  /// rond translucide lisible sur n'importe quelle image.
  /// Sinon : IconButton classique (trailing de ligne / liste).
  const FavoriteToggle.overlay({super.key, required this.entry})
      : showMessage = true,
        overlay = true,
        focusable = false;

  final FavoriteEntry entry;
  final bool showMessage;
  final bool overlay;

  /// `false` : le cœur n'est pas un arrêt de focus à part. Au D-pad, un appui
  /// long sur OK, déclaré au [TvFocus] de la ligne, bascule le favori ; le
  /// toucher reste actif.
  final bool focusable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final favorites = ref.watch(favoritesProvider);
    final profile = ref.watch(currentProfileProvider);
    final isFavorite = favorites.containsKey(_canonicalKey(entry, profile?.id));

    Future<void> onToggle() async {
      final wasFavorite = isFavorite;
      final subscriptionId = ref.read(activeSubscriptionProvider)?.id;
      try {
        await ref.read(favoritesProvider.notifier).toggle(entry);
      } on FavoriteScopeRequired {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l.favoritesNeedScope)));
        }
        return;
      } on StateError catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error.message)));
        }
        return;
      }
      if (!showMessage ||
          !context.mounted ||
          ref.read(currentProfileProvider)?.id != profile?.id ||
          ref.read(activeSubscriptionProvider)?.id != subscriptionId) {
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              wasFavorite
                  ? l.removedFromFavorites(entry.title)
                  : l.addedToFavorites(entry.title),
            ),
            duration: const Duration(milliseconds: 1200),
          ),
        );
    }

    if (overlay) {
      registerTvFavoriteToggle(context, onToggle);
      return ExcludeFocus(
        child: IconButton(
          tooltip: isFavorite ? l.favoritesRemove : l.favoritesAdd,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 31, minHeight: 31),
          icon: Icon(
            isFavorite ? Icons.favorite : Icons.favorite_border,
            size: 18.7,
            color: isFavorite ? _favoriteActive : Colors.white,
            shadows: const [Shadow(blurRadius: 4, color: Colors.black87)],
          ),
          onPressed: onToggle,
        ),
      );
    }

    return _heartButton(
      focusable: focusable,
      onToggle: onToggle,
      isFavorite: isFavorite,
      l: l,
      context: context,
    );
  }

  Widget _heartButton({
    required bool focusable,
    required Future<void> Function() onToggle,
    required bool isFavorite,
    required AppLocalizations l,
    required BuildContext context,
  }) {
    if (!focusable) registerTvFavoriteToggle(context, onToggle);
    final button = IconButton(
      tooltip: isFavorite ? l.favoritesRemove : l.favoritesAdd,
      icon: Icon(
        isFavorite ? Icons.favorite : Icons.favorite_border,
        color: isFavorite ? _favoriteActive : null,
      ),
      onPressed: onToggle,
    );
    return focusable ? button : ExcludeFocus(child: button);
  }

  /// Clé canonique alignée sur [FavoritesNotifier] : les entrées construites à
  /// la volée (écrans détail/cartes) n'ont pas de `profileId` ; on résout le
  /// profil courant pour retrouver la clé persistée `"<profileId>:<type>:<id>"`.
  String _canonicalKey(FavoriteEntry favorite, String? profileId) {
    if (profileId == null || profileId.isEmpty) return favorite.key;
    return '$profileId:${favorite.type.name}:${favorite.id}';
  }
}
