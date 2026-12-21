import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/constants/app_constants.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

const _favoriteActive = Color(0xFFFF5252);

/// Grille de stations : plusieurs colonnes selon la largeur, cartes de
/// hauteur fixe (qui suit la taille du texte système).
SliverGridDelegate radioGridDelegate(
  BuildContext context, {
  required bool isTv,
}) {
  final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
  return SliverGridDelegateWithMaxCrossAxisExtent(
    // 4 colonnes sur TV (960 dp de large), 2 sur téléphone.
    maxCrossAxisExtent: isTv ? 232 : 240,
    mainAxisExtent: 136 * textScale.clamp(1.0, 1.6),
    crossAxisSpacing: isTv ? 20 : 12,
    mainAxisSpacing: isTv ? 20 : 12,
  );
}

/// Carte d'une station radio : logo, nom, pays, puis les deux actions —
/// lecture / arrêt et favori — en boutons ronds.
///
/// À la télécommande la carte entière est la cible de focus : OK lance ou
/// arrête la station, un appui long OK bascule le favori. Les boutons ronds
/// restent cliquables au toucher et ne prennent pas le focus, pour que le
/// D-pad avance de carte en carte sans s'arrêter deux fois sur chacune.
class RadioStationCard extends StatelessWidget {
  const RadioStationCard({
    super.key,
    required this.name,
    required this.subtitle,
    required this.logoUrl,
    required this.isPlaying,
    required this.isFavorite,
    required this.unavailable,
    required this.onToggleStation,
    required this.onToggleFavorite,
    this.autofocus = false,
  });

  final String name;
  final String subtitle;
  final String logoUrl;
  final bool isPlaying;
  final bool isFavorite;
  final bool unavailable;
  final VoidCallback onToggleStation;
  final VoidCallback onToggleFavorite;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TvFocus(
      autofocus: autofocus,
      enableTvEffects: false,
      onActivate: onToggleStation,
      onLongPress: onToggleFavorite,
      child: Builder(
        builder: (context) => ExcludeFocus(
          child: _CardBody(
            name: name,
            subtitle: subtitle,
            logoUrl: logoUrl,
            focused: Focus.of(context).hasFocus,
            isPlaying: isPlaying,
            isFavorite: isFavorite,
            unavailable: unavailable,
            onToggleStation: onToggleStation,
            onToggleFavorite: onToggleFavorite,
          ),
        ),
      ),
    );
  }
}

class _CardBody extends StatelessWidget {
  const _CardBody({
    required this.name,
    required this.subtitle,
    required this.logoUrl,
    required this.focused,
    required this.isPlaying,
    required this.isFavorite,
    required this.unavailable,
    required this.onToggleStation,
    required this.onToggleFavorite,
  });

  final String name;
  final String subtitle;
  final String logoUrl;
  final bool focused;
  final bool isPlaying;
  final bool isFavorite;
  final bool unavailable;
  final VoidCallback onToggleStation;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppConstants.radiusLg);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: focused
            ? Color.alphaBlend(
                scheme.primary.withValues(alpha: 0.12),
                scheme.surfaceContainerLow,
              )
            : isPlaying
                ? scheme.secondaryContainer
                : scheme.surfaceContainerLow,
        borderRadius: radius,
        border: Border.all(
          color: focused
              ? scheme.primary
              : isPlaying
                  ? scheme.primary.withValues(alpha: 0.5)
                  : scheme.outlineVariant.withValues(alpha: 0.5),
          width: focused ? 3 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onToggleStation,
          onLongPress: onToggleFavorite,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Artwork(logoUrl: logoUrl, isPlaying: isPlaying),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    if (unavailable)
                      Expanded(
                        child: Tooltip(
                          message: l.radioStreamUnavailable,
                          child: _UnavailableBadge(label: l.subtitleUnavailable),
                        ),
                      )
                    else ...[
                      _RoundButton(
                        tooltip: isPlaying ? l.radioStop : l.play,
                        icon: isPlaying
                            ? Icons.stop_rounded
                            : Icons.play_arrow_rounded,
                        background: isPlaying
                            ? scheme.primary
                            : scheme.primaryContainer,
                        foreground: isPlaying
                            ? scheme.onPrimary
                            : scheme.onPrimaryContainer,
                        onPressed: onToggleStation,
                      ),
                      const Spacer(),
                    ],
                    _RoundButton(
                      tooltip: isFavorite ? l.favoritesRemove : l.favoritesAdd,
                      icon: isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      background: scheme.surfaceContainerHighest,
                      foreground:
                          isFavorite ? _favoriteActive : scheme.onSurfaceVariant,
                      size: 38,
                      onPressed: onToggleFavorite,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bouton circulaire : lecture / arrêt (teinte du bouton « Démarrer » des
/// fiches) ou favori (teinte neutre).
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.size = 44,
  });

  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: size * 0.58,
        style: IconButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          shape: const CircleBorder(),
        ),
        icon: Icon(icon),
        onPressed: onPressed,
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.logoUrl, required this.isPlaying});

  final String logoUrl;
  final bool isPlaying;

  static const double _size = 44;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget placeholder() => Container(
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [scheme.primaryContainer, scheme.tertiaryContainer],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Icon(
            isPlaying ? Icons.graphic_eq_rounded : Icons.radio_rounded,
            color: scheme.primary,
            size: 22,
          ),
        );
    if (logoUrl.isEmpty) return placeholder();
    return ClipOval(
      child: OrbitCachedImage(
        imageUrl: logoUrl,
        width: _size,
        height: _size,
        fit: BoxFit.cover,
        placeholder: (_, __) => placeholder(),
        errorWidget: (_, __, ___) => placeholder(),
      ),
    );
  }
}

class _UnavailableBadge extends StatelessWidget {
  const _UnavailableBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 16,
              color: scheme.onErrorContainer,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
