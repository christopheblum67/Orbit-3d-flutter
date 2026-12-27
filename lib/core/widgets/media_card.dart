import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/core/widgets/app_card.dart';
import 'package:orbit_3d_flutter/core/widgets/secure_cached_image.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/providers/preferences_provider.dart';

bool isTvMediaLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= 900;

/// Largeur de décodage (pixels physiques) des affiches de [MediaCard],
/// arrondie à un multiple de 64 pour éviter un redimensionnement par
/// contrainte non entière. Les préchargements l'utilisent pour télécharger la
/// même vignette que la tuile.
int mediaCardPosterDecodeWidth(BuildContext context) {
  final dpr = MediaQuery.devicePixelRatioOf(context);
  return ((isTvMediaLayout(context) ? 160 : kPhonePosterLogicalWidth) *
              dpr /
              64)
          .ceil() *
      64;
}

/// Largeur logique (dp) retenue pour décoder une affiche sur téléphone : la
/// grille limite une tuile à 125 dp (`maxCrossAxisExtent`) et les rangées de
/// l'accueil à ≈ 140 dp. L'ancienne valeur (200 dp) faisait décoder ≈ 2,6 fois
/// trop de pixels et, au-delà de 3,2 de densité, dépassait
/// [kThumbnailMaxDecodeWidth] : la tuile demandait alors l'image d'origine sous
/// une autre clé de cache que le préchargement (deux fichiers par affiche).
const double kPhonePosterLogicalWidth = 140;

/// Grille d'affiches commune (films, séries, favoris, navigation, matchmaking).
///
/// Même densité que XCIPTV : 5 colonnes sur TV, environ 3 en portrait sur
/// téléphone, affiches 2:3 avec titre incrusté. `childAspectRatio` est conservé
/// pour compatibilité des appels mais n'est plus utilisé.
SliverGridDelegate mediaCardGridDelegate(
  BuildContext context, {
  double? childAspectRatio,
}) =>
    isTvMediaLayout(context)
        ? const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 5,
            childAspectRatio: 0.67,
            crossAxisSpacing: 20,
            mainAxisSpacing: 20,
          )
        : const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 125,
            childAspectRatio: 0.67,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          );

/// Grille pleine largeur (matchmaking) : affiches compactes, 7 à 8 par ligne
/// sur TV, nombre de colonnes entier donc aucune tuile coupée à l'horizontale.
SliverGridDelegate mediaCardFullWidthGridDelegate(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final tv = isTvMediaLayout(context);
  final spacing = tv ? 10.0 : 6.0;
  final tile = tv ? 112.0 : 92.0;
  final raw = ((width - 32 + spacing) / (tile + spacing)).floor();
  final columns = tv ? raw.clamp(7, 8) : raw.clamp(3, 10);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    childAspectRatio: 0.67,
    crossAxisSpacing: spacing,
    mainAxisSpacing: spacing,
  );
}

/// Carte média (film / série) : poster, badge d'âge, note, méta.
class MediaCard extends ConsumerWidget {
  const MediaCard({
    super.key,
    required this.title,
    required this.posterUrl,
    required this.year,
    required this.genre,
    required this.rating,
    required this.ageLabel,
    required this.fallbackIcon,
    this.favoriteOverlay,
    this.onTap,
    this.onLongPress,
    this.isNew = false,
    this.highlightTitle = false,
    this.topBadge,
    this.matchPercent, // % d'affinité matchmaking (affiché sur la ligne méta)
    this.voteCount, // Nombre de votes (ex: TMDB) - affiché sur la ligne méta
    this.overview, // Synopsis (aperçu 2 lignes sous la méta, si fourni)
    this.posterFit = BoxFit.cover,
    this.posterPadding = EdgeInsets.zero,
    this.focusable = true,
    this.showYear = true,
    this.titleFontSize,
    this.ratingAboveAffinity = false,
    this.posterFallbackBuilder,
    this.slowPosterBuilder,
    this.titleOverlay = false,
  });

  /// Si la jaquette du catalogue met plus de [slowPosterDelay] à arriver,
  /// remplace le placeholder par ce widget (ex. affiche TMDB). La jaquette du
  /// catalogue reprend la main dès qu'elle est disponible.
  final Widget Function(BuildContext context, Widget fallback)?
      slowPosterBuilder;
  static const Duration slowPosterDelay = Duration(milliseconds: 1200);

  /// Style XCIPTV : titre incrusté en bas de l'affiche sur fond semi-transparent,
  /// badges de note et d'affinité en cercle, sans ligne de méta sous l'affiche.
  final bool titleOverlay;

  /// Faux quand un TvFocus parent gère déjà le focus D-pad de la tuile.
  ///
  /// Sinon la carte (InkWell) et le cœur favori ajoutent des nœuds de focus
  /// imbriqués dans la tuile : le D-pad s'arrêtait dessus sans halo, voire
  /// sautait vers le cœur au lieu de la tuile voisine.
  final bool focusable;

  /// Affiche l'année dans la ligne méta.
  final bool showYear;

  /// Taille du titre ; null = taille par défaut selon la largeur d'écran.
  final double? titleFontSize;
  final bool ratingAboveAffinity;
  final Widget Function(BuildContext context, Widget fallback)?
      posterFallbackBuilder;

  /// Ajustement de l'image dans la tuile.
  ///
  /// `cover` convient aux affiches (films, séries) qui doivent remplir la
  /// tuile. Les logos de chaînes sont des wordmarks très larges : en `cover`
  /// dans une tuile haute, ils sont zoomés jusqu'à deborder puis rognés, ce
  /// qui les rend « trop gros ». Passer `contain` avec une petite marge laisse
  /// le logo entier visible à sa taille naturelle.
  final BoxFit posterFit;

  /// Marge intérieure autour de l'image (utile avec [posterFit] = contain).
  final EdgeInsets posterPadding;

  final String title;
  final String posterUrl;
  final int year;
  final String genre;
  final double rating;
  final String? ageLabel;
  final IconData fallbackIcon;

  /// Widget superposé en bas-droit du poster (ex. cœur favori permanent).
  final Widget? favoriteOverlay;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Affiche le badge "NOUVEAU" si true.
  final bool isNew;

  /// Met en évidence une nouveauté détectée depuis la dernière mise à jour.
  final bool highlightTitle;

  /// Widget superposé en haut-gauche du poster (ex. numéro de rang FlixPatrol).
  final Widget? topBadge;

  /// % d'affinité matchmaking (ex: 87%). Si fourni, affiché sur la ligne méta.
  final int? matchPercent;

  /// Nombre de votes (ex. TMDB). Affiché formaté sur la ligne méta.
  final int? voteCount;

  /// Synopsis / aperçu affiché en 2 lignes sous la ligne méta.
  final String? overview;

  String? get _voteCountLabel {
    final votes = voteCount ?? 0;
    if (votes <= 0) return null;
    if (votes >= 1000) {
      final k = votes / 1000;
      return k >= 100
          ? '${k.round()}K votes'
          : '${k.toStringAsFixed(1)}K votes';
    }
    return '$votes votes';
  }

  /// Description sémantique complète de la carte pour les lecteurs d'écran
  /// (TalkBack / VoiceOver). Regroupe titre, année, genre, note, âge, statut
  /// et synopsis afin qu'une carte soit annoncée en une seule lecture.
  String get _accessibilityLabel {
    final parts = <String>[
      title,
      if (year > 0) '$year',
      if (genre.isNotEmpty) genre,
      if (rating > 0) 'Note ${rating.toStringAsFixed(1)} sur 10',
      if (ageLabel != null && ageLabel!.isNotEmpty) 'Classé $ageLabel',
      if (isNew) 'Nouveau',
      if (matchPercent != null) 'Compatibilité $matchPercent%',
      if (_voteCountLabel != null) _voteCountLabel!,
      if (overview != null && overview!.isNotEmpty) overview!,
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    // `select` sur le seul champ consommé, et non sur l'objet entier.
    //
    // `MediaCard` est instancié des milliers de fois dans les grilles. Sans
    // `select`, *toute* écriture dans `preferencesProvider` — thème, langue,
    // notifications, contrôle parental… — invalidait le provider et
    // reconstruisait toutes les tuiles visibles de toutes les grilles, pour
    // un unique `double`.
    final fontScale = ref.watch(preferencesProvider.select((p) => p.fontScale));
    final compactLayout = isTvMediaLayout(context);
    final posterDecodeWidth = mediaCardPosterDecodeWidth(context);
    final metaStyle = TextStyle(
      color: scheme.onSurfaceVariant,
      fontSize: (compactLayout ? 10 : 12) * fontScale,
    );
    registerTvLongPress(context, onLongPress);
    return Semantics(
      container: true,
      label: _accessibilityLabel,
      child: AppCard(
        padding: EdgeInsets.zero,
        focusable: focusable,
        borderRadius: BorderRadius.zero,
        color: Colors.transparent,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Padding(
                    padding: posterPadding,
                    child: posterUrl.isNotEmpty
                        ? SecureCachedImage(
                            imageUrl: posterUrl,
                            fit: posterFit,
                            memCacheWidth: posterDecodeWidth,
                            memCacheHeight: (posterDecodeWidth / 0.72).round(),
                            fadeInDuration: const Duration(milliseconds: 60),
                            fadeOutDuration: Duration.zero,
                            placeholder: (context, url) {
                              final base = _PosterFallback(
                                scheme: scheme,
                                icon: fallbackIcon,
                              );
                              final slow = slowPosterBuilder;
                              return slow == null
                                  ? base
                                  : _SlowPosterPlaceholder(
                                      base: base,
                                      builder: slow,
                                    );
                            },
                            errorWidget: (context, url, error) =>
                                posterFallbackBuilder?.call(
                                  context,
                                  _PosterFallback(
                                    scheme: scheme,
                                    icon: fallbackIcon,
                                  ),
                                ) ??
                                _PosterFallback(
                                  scheme: scheme,
                                  icon: fallbackIcon,
                                ),
                          )
                        : posterFallbackBuilder?.call(
                              context,
                              _PosterFallback(
                                scheme: scheme,
                                icon: fallbackIcon,
                              ),
                            ) ??
                            _PosterFallback(scheme: scheme, icon: fallbackIcon),
                  ),
                  // Poster + titre d'abord ; les badges arrivent juste après.
                  Positioned.fill(
                    child: _DeferredBadges(
                      children: [
                        if (topBadge != null ||
                            (ageLabel != null && ageLabel!.isNotEmpty) ||
                            isNew)
                          Positioned(
                            left: 8,
                            top: 8,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (topBadge != null) topBadge!,
                                if (ageLabel != null &&
                                    ageLabel!.isNotEmpty) ...[
                                  if (topBadge != null)
                                    const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.primary,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      ageLabel!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: scheme.onPrimary,
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                ],
                                if (isNew) ...[
                                  if (topBadge != null ||
                                      (ageLabel != null &&
                                          ageLabel!.isNotEmpty))
                                    const SizedBox(height: 4),
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: ratingAboveAffinity ? 5 : 8,
                                      vertical: ratingAboveAffinity ? 2 : 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.error,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      'NOUVEAU',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: scheme.onError,
                                            fontWeight: FontWeight.w800,
                                            fontSize:
                                                ratingAboveAffinity ? 7 : 10,
                                          ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        if (!titleOverlay &&
                            ratingAboveAffinity &&
                            ((matchPercent != null && matchPercent! > 0) ||
                                rating > 0))
                          Positioned(
                            left: 8,
                            bottom: 8,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (rating > 0) _RatingBadge(rating: rating),
                                if (rating > 0 &&
                                    matchPercent != null &&
                                    matchPercent! > 0)
                                  const SizedBox(height: 4),
                                if (matchPercent != null && matchPercent! > 0)
                                  _AffinityBadge(percent: matchPercent!),
                              ],
                            ),
                          ),
                        if (!titleOverlay &&
                            !ratingAboveAffinity &&
                            matchPercent != null &&
                            matchPercent! > 0)
                          Positioned(
                            left: 8,
                            bottom: 8,
                            child: _AffinityBadge(percent: matchPercent!),
                          ),
                        if (titleOverlay && rating > 0)
                          Positioned(
                            right: 0,
                            top: 0,
                            child: _CircleBadge(
                              label: rating.toStringAsFixed(1),
                              color: Colors.amber,
                            ),
                          ),
                        if (!titleOverlay && !ratingAboveAffinity && rating > 0)
                          Positioned(
                            right: 8,
                            top: 8,
                            child: _RatingBadge(rating: rating),
                          ),
                      ],
                    ),
                  ),
                  if (!titleOverlay && favoriteOverlay != null)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: focusable
                          ? favoriteOverlay!
                          : ExcludeFocus(child: favoriteOverlay!),
                    ),
                  if (titleOverlay)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final narrow = box.maxWidth < 130;
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if ((matchPercent != null && matchPercent! > 0) ||
                                  favoriteOverlay != null)
                                Padding(
                                  padding: EdgeInsets.zero,
                                  child: Transform.translate(
                                    offset: const Offset(0, 4),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        if (matchPercent != null &&
                                            matchPercent! > 0)
                                          _DeferredBadge(
                                            placeholderSize: 30.8,
                                            child: _CircleBadge(
                                              label: '$matchPercent%',
                                              color: scheme.primary,
                                              fontSize: 13.2,
                                              size: 30.8,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        const Spacer(),
                                        if (favoriteOverlay != null)
                                          focusable
                                              ? favoriteOverlay!
                                              : ExcludeFocus(
                                                  child: favoriteOverlay!,
                                                ),
                                      ],
                                    ),
                                  ),
                                ),
                              Container(
                                width: double.infinity,
                                color: Colors.black.withValues(alpha: 0.6),
                                padding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: narrow ? 4 : 6,
                                ),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: (narrow ? 11.5 : 14) * 1.15 * 2,
                                  ),
                                  child: Text(
                                    title,
                                    maxLines: 2,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: highlightTitle
                                          ? scheme.error
                                          : Colors.white,
                                      fontWeight: highlightTitle
                                          ? FontWeight.w900
                                          : FontWeight.w700,
                                      fontSize: narrow ? 11.5 : 14,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (!titleOverlay)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: highlightTitle
                                ? FontWeight.w900
                                : FontWeight.w700,
                            color: highlightTitle ? scheme.error : null,
                            fontSize:
                                titleFontSize ?? (compactLayout ? 13 : 15),
                          ),
                    ),
                    const SizedBox(height: 4),
                    if ((showYear && year > 0) ||
                        genre.isNotEmpty ||
                        _voteCountLabel != null)
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 2,
                        children: [
                          if (showYear && year > 0)
                            Text('$year', style: metaStyle),
                          if (genre.isNotEmpty) Text(genre, style: metaStyle),
                          if (_voteCountLabel != null)
                            Text(_voteCountLabel!, style: metaStyle),
                        ],
                      ),
                    if (overview != null && overview!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        overview!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: (compactLayout ? 9 : 11) * fontScale,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Affiche ses badges un court instant après le poster et le titre, pour que
/// la jaquette apparaisse d'abord seule.
class _DeferredBadges extends StatefulWidget {
  const _DeferredBadges({required this.children});

  final List<Widget> children;

  @override
  State<_DeferredBadges> createState() => _DeferredBadgesState();
}

class _DeferredBadgesState extends State<_DeferredBadges> {
  bool _ready = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    return Stack(children: widget.children);
  }
}

class _DeferredBadge extends StatefulWidget {
  const _DeferredBadge({required this.child, required this.placeholderSize});

  final Widget child;
  final double placeholderSize;

  @override
  State<_DeferredBadge> createState() => _DeferredBadgeState();
}

class _DeferredBadgeState extends State<_DeferredBadge> {
  bool _ready = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ready
      ? widget.child
      : SizedBox.square(dimension: widget.placeholderSize);
}

/// Badge rond (note ou affinité) : fond noir translucide, anneau coloré, texte
/// réduit pour tenir dans le cercle.
class _CircleBadge extends StatelessWidget {
  const _CircleBadge({
    required this.label,
    required this.color,
    this.fontSize = 12,
    this.fontWeight = FontWeight.w800,
    this.size = 22,
  });

  final String label;
  final Color color;
  final double fontSize;
  final FontWeight fontWeight;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.5),
        border: Border.all(color: color, width: 1.5),
      ),
      child: FittedBox(
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: fontWeight,
          ),
        ),
      ),
    );
  }
}

class _RatingBadge extends StatelessWidget {
  const _RatingBadge({required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star, size: 14, color: Colors.amber),
          const SizedBox(width: 3),
          Text(
            rating.toStringAsFixed(1),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

/// Badge d'affinité personnelle (matchmaking), ancré en bas à gauche du poster.
///
/// L'ancrage haut-droit porte déjà la note et le haut-gauche l'âge / NOUVEAU /
/// rang ; le bas-droit est réservé au cœur favori. Le bas-gauche était donc le
/// seul emplacement libre, et il laisse la ligne de méta (année, genre) nette.
class _AffinityBadge extends StatelessWidget {
  const _AffinityBadge({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.favorite, size: 12, color: scheme.primary),
          const SizedBox(width: 3),
          Text(
            '$percent%',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _SlowPosterPlaceholder extends StatefulWidget {
  const _SlowPosterPlaceholder({required this.base, required this.builder});

  final Widget base;
  final Widget Function(BuildContext context, Widget fallback) builder;

  @override
  State<_SlowPosterPlaceholder> createState() => _SlowPosterPlaceholderState();
}

class _SlowPosterPlaceholderState extends State<_SlowPosterPlaceholder> {
  Timer? _timer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(MediaCard.slowPosterDelay, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _slow ? widget.builder(context, widget.base) : widget.base;
}

class _PosterFallback extends StatelessWidget {
  const _PosterFallback({required this.scheme, required this.icon});

  final ColorScheme scheme;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [scheme.primaryContainer, scheme.tertiaryContainer],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(icon, size: 44, color: scheme.primary),
    );
  }
}
