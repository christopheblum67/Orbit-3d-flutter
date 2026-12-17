import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/directional_focus_boundary.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/cast.dart';

/// Carrousel horizontal d'acteurs réutilisable (Film + Série guests)
/// Style Allociné : photo circulaire + nom + rôle, navigation D-pad TV
class CastCarousel extends StatelessWidget {
  final List<Actor> actors;
  final String? title;
  final bool showCharacter;
  final int? maxVisible;
  final Function(Actor)? onActorTap;
  final double itemWidth;
  final double imageSize;
  final bool autofocus;

  const CastCarousel({
    super.key,
    required this.actors,
    this.title,
    this.showCharacter = true,
    this.maxVisible,
    this.onActorTap,
    this.itemWidth = 130,
    this.imageSize = 100,
    this.autofocus = true,
  });

  @override
  Widget build(BuildContext context) {
    if (actors.isEmpty) return const SizedBox.shrink();

    final visibleActors =
        maxVisible != null ? actors.take(maxVisible!).toList() : actors;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final hasCharacter = showCharacter &&
        visibleActors.any((actor) => actor.character.isNotEmpty);
    final hasGuest = visibleActors.any((actor) => actor.isGuestStar);
    final textHeight = 8 +
        scaler.scale(13) * 2 * 1.2 +
        (hasCharacter ? 2 + scaler.scale(13) * 2 * 1.2 : 0) +
        (hasGuest ? 10 + scaler.scale(12) * 1.4 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  AppLocalizations.of(context).castActorsCount(actors.length),
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          height: imageSize + math.max(showCharacter ? 64 : 40, textHeight),
          child: DirectionalFocusBoundary(
            lockedAxis: Axis.horizontal,
          child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: visibleActors.length,
              separatorBuilder: (_, __) => const SizedBox(width: 16),
              itemBuilder: (context, index) {
                final actor = visibleActors[index];
                return _ActorCard(
                  actor: actor,
                  showCharacter: showCharacter,
                  imageSize: imageSize,
                  itemWidth: itemWidth,
                  autofocus: autofocus && index == 0,
                  onTap: () => onActorTap?.call(actor),
                );
              },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ActorCard extends StatelessWidget {
  final Actor actor;
  final bool showCharacter;
  final double imageSize;
  final double itemWidth;
  final VoidCallback? onTap;
  final bool autofocus;

  const _ActorCard({
    required this.actor,
    required this.showCharacter,
    required this.imageSize,
    required this.itemWidth,
    this.onTap,
    this.autofocus = false,
  });

  String _accessibilityLabel(AppLocalizations l) {
    final parts = <String>[
      actor.name,
      if (showCharacter && actor.character.isNotEmpty)
        l.castAsCharacter(actor.character),
      if (actor.isGuestStar) l.castGuestBadge,
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Semantics(
      container: true,
      label: _accessibilityLabel(l),
      button: onTap != null,
      child: TvFocus(
        autofocus: autofocus,
        onActivate: onTap,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: itemWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Photo circulaire
                KeyedSubtree(
                  key: ValueKey('actor-photo-${actor.id}-${actor.source.name}'),
                  child: Container(
                    width: imageSize,
                    height: imageSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.2),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: actor.hasProfile
                          ? OrbitCachedImage(
                              imageUrl: actor.profileUrl,
                              fit: BoxFit.cover,
                              width: imageSize,
                              height: imageSize,
                              placeholder: (context, url) => Container(
                                color: Colors.grey[800],
                                child: const Center(
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              ),
                              errorWidget: (context, url, error) =>
                                  _buildPlaceholder(),
                            )
                          : _buildPlaceholder(),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Nom de l'acteur - TV: 2 lignes max, wrap
                Text(
                  actor.name,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (showCharacter && actor.character.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  // Rôle/personnage - TV: 2 lignes max, wrap
                  Text(
                    actor.character,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                      height: 1.2,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                // Badge source (debug/dev)
                if (actor.isGuestStar) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: Colors.amber.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      AppLocalizations.of(context).castGuestBadge,
                      style: const TextStyle(
                        color: Colors.amber,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      color: Colors.grey[800],
      child: const Icon(
        Icons.person_outline,
        size: 40,
        color: Colors.white54,
      ),
    );
  }
}

/// Variante compacte pour les petits espaces (ex: header série)
class CompactCastCarousel extends StatelessWidget {
  final List<Actor> actors;
  final String? title;
  final int maxVisible;
  final Function(Actor)? onActorTap;

  const CompactCastCarousel({
    super.key,
    required this.actors,
    this.title,
    this.maxVisible = 8,
    this.onActorTap,
  });

  @override
  Widget build(BuildContext context) {
    if (actors.isEmpty) return const SizedBox.shrink();

    final visibleActors = actors.take(maxVisible).toList();
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              title!,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        SizedBox(
          height: 95,
          child: DirectionalFocusBoundary(
            lockedAxis: Axis.horizontal,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: visibleActors.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final actor = visibleActors[index];
              return _CompactActorCard(
                actor: actor,
                onTap: () => onActorTap?.call(actor),
              );
            },
            ),
          ),
        ),
      ],
    );
  }
}

class _CompactActorCard extends StatelessWidget {
  final Actor actor;
  final VoidCallback? onTap;

  const _CompactActorCard({required this.actor, this.onTap});

  String _accessibilityLabel(AppLocalizations l) {
    final parts = <String>[
      actor.name,
      if (actor.character.isNotEmpty) l.castAsCharacter(actor.character),
      if (actor.isGuestStar) l.castGuestBadge,
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: _accessibilityLabel(AppLocalizations.of(context)),
      button: onTap != null,
      child: TvFocus(
        onActivate: onTap,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: 80,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                KeyedSubtree(
                  key: ValueKey('actor-photo-${actor.id}-compact'),
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.15),
                      ),
                    ),
                    child: ClipOval(
                      child: actor.hasProfile
                          ? OrbitCachedImage(
                              imageUrl: actor.profileUrl,
                              fit: BoxFit.cover,
                              width: 60,
                              height: 60,
                              placeholder: (_, __) => Container(
                                color: Colors.grey[800],
                                child: const Center(
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                              errorWidget: (_, __, ___) => Container(
                                color: Colors.grey[800],
                                child: const Icon(
                                  Icons.person_outline,
                                  size: 24,
                                  color: Colors.white54,
                                ),
                              ),
                            )
                          : Container(
                              color: Colors.grey[800],
                              child: const Icon(
                                Icons.person_outline,
                                size: 24,
                                color: Colors.white54,
                              ),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  actor.name,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (actor.character.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    actor.character,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 9,
                      fontStyle: FontStyle.italic,
                      height: 1.2,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
