import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';

/// Réglages d'affichage des catégories Films / Séries.
///
/// Les réglages sont **par abonnement** : le contenu servi par une ligne ne
/// dépend que de cette ligne. Changer d'utilisateur ne change rien, changer
/// d'abonnement restaure ses propres préférences.
class CategoryFilterScreen extends ConsumerStatefulWidget {
  const CategoryFilterScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<CategoryFilterScreen> createState() =>
      _CategoryFilterScreenState();
}

class _CategoryFilterScreenState extends ConsumerState<CategoryFilterScreen>
    with SingleTickerProviderStateMixin {
  bool _scanning = false;
  late final TabController _tabController;
  final List<FocusNode> _tabFocusNodes =
      List.generate(3, (index) => FocusNode(debugLabel: 'Category tab $index'));

  /// Première tuile de chaque onglet : cible du focus après un changement
  /// d'onglet par les bords gauche/droite de la grille.
  final List<FocusNode> _firstTileNodes = List.generate(
    3,
    (index) => FocusNode(debugLabel: 'Category first tile $index'),
  );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    // À l'ouverture, la liste peut être périmée (catégORIES ajoutées ou
    // renommées par le panel, changement d'abonnement). `rescan` respecte le
    // TTL de 12 h : n'y a une requête réseau que si le scan précédent est
    // réellement périmé. Le `_rescan` manuel reste disponible.
    WidgetsBinding.instance.addPostFrameCallback((_) => _rescan());
  }

  @override
  void dispose() {
    for (final node in [..._tabFocusNodes, ..._firstTileNodes]) {
      node.dispose();
    }
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _rescan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    final notifier = ref.read(vodCategoryFilterProvider.notifier);
    // `force: true` : ce rescannen est déclenché à chaque ouverture (ou par un
    // appui manuel) et doit rafraîchir la liste sans attendre le TTL.
    final done = await notifier.rescan(force: true);
    if (!mounted) return;
    setState(() => _scanning = false);
    if (!done) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).categoryScanFailed),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final sub = ref.watch(activeSubscriptionProvider);
    final filter = ref.watch(vodCategoryFilterProvider);
    final notifier = ref.read(vodCategoryFilterProvider.notifier);
    final vodSource = ref.watch(vodCategoriesProvider);
    final seriesSource = ref.watch(seriesCategoriesProvider);
    final liveChannels =
        ref.watch(liveChannelsAllProvider).value ?? const <Channel>[];
    final liveCategories = _liveCategories(liveChannels);
    // Catalogue preferential : celui du scan s'il existe (donc même les
    // catégories sans contenu), sinon la réponse live du panel.
    final vodCategories = filter.knownVodCategories.isNotEmpty
        ? filter.knownVodCategories
        : (vodSource.value ?? const <MediaCategory>[]);
    final seriesCategories = filter.knownSeriesCategories.isNotEmpty
        ? filter.knownSeriesCategories
        : (seriesSource.value ?? const <MediaCategory>[]);

    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/home'),
              ),
              title: Text(l.categoryTitle),
              actions: [
                if (filter.hiddenCount > 0)
                  TextButton(
                    onPressed: notifier.resetToAllVisible,
                    child: Text(l.categoryShowAll),
                  ),
              ],
            ),
      body: sub == null
          ? Center(child: Text(l.accountNoSubscription))
          : Column(
              children: [
                _SubscriptionHeader(
                  subscriptionName: sub.name,
                  scannedAt: filter.scannedAt,
                  scanning: _scanning,
                  onRescan: _rescan,
                  compact: widget.embedded,
                  onShowAll: filter.hiddenCount > 0
                      ? notifier.resetToAllVisible
                      : null,
                ),
                SizedBox(
                  height: widget.embedded ? 38 : null,
                  child: TabBar(
                    controller: _tabController,
                    onFocusChange: (focused, index) {
                      if (focused && !_tabFocusNodes[index].hasFocus) {
                        _tabFocusNodes[index].requestFocus();
                      }
                    },
                    labelStyle:
                        widget.embedded ? const TextStyle(fontSize: 14) : null,
                    tabs: [
                      _focusTab(
                          0, l.liveTv, filter.hiddenLiveCategoryIds.length,),
                      _focusTab(1, l.films, filter.hiddenVodCategoryIds.length),
                      _focusTab(
                          2, l.series, filter.hiddenSeriesCategoryIds.length,),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _CategoryGrid(
                        title: l.liveTv,
                        emptyMessage: l.categoryEmptyLive,
                        categories: liveCategories,
                        isHidden: filter.isLiveHidden,
                        onToggle: notifier.setLiveCategoryVisible,
                        channels: true,
                        compact: widget.embedded,
                        firstTileNode: _firstTileNodes[0],
                        onEdge: _switchTab,
                      ),
                      _CategoryGrid(
                        title: l.films,
                        emptyMessage: l.categoryEmptyMovies,
                        categories: vodCategories,
                        isHidden: filter.isVodHidden,
                        onToggle: notifier.setVodCategoryVisible,
                        compact: widget.embedded,
                        firstTileNode: _firstTileNodes[1],
                        onEdge: _switchTab,
                      ),
                      _CategoryGrid(
                        title: l.series,
                        emptyMessage: l.categoryEmptySeries,
                        categories: seriesCategories,
                        isHidden: filter.isSeriesHidden,
                        onToggle: notifier.setSeriesCategoryVisible,
                        compact: widget.embedded,
                        firstTileNode: _firstTileNodes[2],
                        onEdge: _switchTab,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  /// Bord gauche/droite de la grille : passe à l'onglet voisin (Live / Films /
  /// Séries) et replace le focus sur la première catégorie du nouvel onglet.
  ///
  /// [towardsEnd] est vrai pour un appui vers la droite physique ; le sens de
  /// lecture arabe l'inverse.
  void _switchTab(bool towardsEnd) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final step = (towardsEnd ? 1 : -1) * (rtl ? -1 : 1);
    final next = _tabController.index + step;
    if (next < 0 || next >= _tabController.length) return;
    final tabNode = _tabFocusNodes[next];
    tabNode.requestFocus();
    _focusFirstTile(next, tabNode);
  }

  /// Pose le focus sur la première catégorie de l'onglet [tab] dès qu'elle est
  /// affichée et focalisable : pendant le glissement entre onglets, la page
  /// d'arrivée n'accepte pas encore le focus.
  void _focusFirstTile(int tab, FocusNode tabNode, {int attempt = 0}) {
    Future<void>.delayed(const Duration(milliseconds: 100), () {
      if (!mounted || !tabNode.hasFocus) return;
      final first = _firstTileNodes[tab];
      final ready = !_tabController.indexIsChanging &&
          first.context != null &&
          first.canRequestFocus;
      if (ready) {
        first.requestFocus();
      } else if (attempt < 15) {
        _focusFirstTile(tab, tabNode, attempt: attempt + 1);
      }
    });
  }

  /// Onglet qui s'active dès qu'il reçoit le focus (D-pad gauche/droite).
  Widget _focusTab(int index, String label, int hiddenCount) {
    return Focus(
      focusNode: _tabFocusNodes[index],
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final direction = event.logicalKey == LogicalKeyboardKey.arrowRight
            ? 1
            : event.logicalKey == LogicalKeyboardKey.arrowLeft
                ? -1
                : 0;
        final rtl = Directionality.of(context) == TextDirection.rtl;
        final next = index + (rtl ? -direction : direction);
        if (direction == 0 || next < 0 || next >= _tabFocusNodes.length) {
          return KeyEventResult.ignored;
        }
        _tabFocusNodes[next].requestFocus();
        return KeyEventResult.handled;
      },
      onFocusChange: (focused) {
        if (focused && _tabController.index != index) {
          _tabController.animateTo(index);
        }
      },
      child: Tab(
        text: hiddenCount > 0
            ? AppLocalizations.of(context).categoryHidden(label, hiddenCount)
            : label,
      ),
    );
  }

  /// Catégories Live dérivées des chaînes (sans masquage), clé = [liveCategoryKey].
  static List<MediaCategory> _liveCategories(List<Channel> channels) {
    final names = <String, String>{};
    final counts = <String, int>{};
    for (final c in channels) {
      final key = liveCategoryKey(c);
      if (key.isEmpty) continue;
      names.putIfAbsent(
        key,
        () => c.groupLabel.isNotEmpty ? c.groupLabel : key,
      );
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return [
      for (final e in names.entries)
        MediaCategory(id: e.key, name: e.value, count: counts[e.key] ?? 0),
    ];
  }
}

class _SubscriptionHeader extends StatelessWidget {
  const _SubscriptionHeader({
    required this.subscriptionName,
    required this.scannedAt,
    required this.scanning,
    required this.onRescan,
    this.compact = false,
    this.onShowAll,
  });

  final String subscriptionName;
  final DateTime? scannedAt;
  final bool scanning;
  final Future<void> Function() onRescan;
  final bool compact;
  final VoidCallback? onShowAll;

  String _scannedLabel(AppLocalizations l) {
    final at = scannedAt;
    if (at == null) return l.categoryNeverScanned;
    final days = DateTime.now().difference(at).inDays;
    if (days <= 0) return l.categoryScannedToday;
    if (days == 1) return l.categoryScannedYesterday;
    return l.categoryScannedDaysAgo(days);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context);
    if (compact) {
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subscriptionName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium,),
                Text(l.categorySubscriptionSettings(_scannedLabel(l)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,),
              ],
            ),
          ),
          if (onShowAll != null)
            IconButton(
              tooltip: l.categoryShowAll,
              icon: const Icon(Icons.visibility_outlined, size: 18),
              onPressed: onShowAll,
            ),
          IconButton(
            tooltip: scanning ? l.categoryScanning : l.categoryRescan,
            onPressed: scanning ? null : onRescan,
            icon: scanning
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded, size: 18),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.dns_rounded,
                  size: 18, color: theme.colorScheme.primary,),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  subscriptionName,
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l.categorySubscriptionSettings(_scannedLabel(l)),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: scanning ? null : onRescan,
              icon: scanning
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(scanning ? l.categoryScanning : l.categoryRescan),
            ),
          ),
        ],
      ),
    );
  }
}

/// Grille multi-colonnes des catégories d'un onglet.
///
/// Le nombre de colonnes est calculé ici (et non par un délégué « largeur
/// maximale ») pour que chaque tuile sache si elle touche le bord gauche ou
/// droit : c'est ce qui permet de changer d'onglet au D-pad sans jamais
/// intercepter les flèches qui déplacent le focus dans la grille.
class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({
    required this.title,
    required this.emptyMessage,
    required this.categories,
    required this.isHidden,
    required this.onToggle,
    required this.firstTileNode,
    required this.onEdge,
    this.channels = false,
    this.compact = false,
  });

  static const double _padding = 12;
  static const double _crossSpacing = 8;
  static const double _mainSpacing = 6;

  final bool channels;
  final bool compact;
  final String title;
  final String emptyMessage;
  final List<MediaCategory> categories;
  final bool Function(String categoryId) isHidden;
  final Future<void> Function(String categoryId, bool visible) onToggle;

  /// Focus de la première tuile, pour y revenir après un changement d'onglet.
  final FocusNode firstTileNode;

  /// Appelé quand une flèche gauche/droite n'a plus de tuile voisine ; le
  /// paramètre vaut `true` pour la droite physique.
  final void Function(bool towardsEnd) onEdge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (categories.isEmpty) {
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            child: Text(
              emptyMessage,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
    }
    final sorted = [...categories]..sort((a, b) => a.name.compareTo(b.name));
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final maxExtent = compact ? 300.0 : 360.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = math.max(
          1,
          ((constraints.maxWidth - 2 * _padding) / (maxExtent + _crossSpacing))
              .ceil(),
        );
        return CustomScrollView(
          // Les tuiles voisines doivent exister pour que le D-pad les trouve
          // avant que le défilement ne les construise.
          cacheExtent: 600,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  '$title (${categories.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(_padding, 0, _padding, 32),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: _crossSpacing,
                  mainAxisSpacing: _mainSpacing,
                  mainAxisExtent: compact ? 64 : 84,
                ),
                itemCount: sorted.length,
                itemBuilder: (context, index) {
                  final category = sorted[index];
                  final column = index % columns;
                  final atStart = column == 0;
                  final atEnd = column == columns - 1 || index == sorted.length - 1;
                  return _CategoryTile(
                    key: ValueKey(category.id),
                    category: category,
                    hidden: isHidden(category.id),
                    channels: channels,
                    compact: compact,
                    onToggle: onToggle,
                    focusNode: index == 0 ? firstTileNode : null,
                    // Droite physique : l'ordre des colonnes s'inverse en RTL.
                    onLeftEdge: (rtl ? atEnd : atStart)
                        ? () => onEdge(false)
                        : null,
                    onRightEdge: (rtl ? atStart : atEnd)
                        ? () => onEdge(true)
                        : null,
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    super.key,
    required this.category,
    required this.hidden,
    required this.channels,
    required this.compact,
    required this.onToggle,
    this.focusNode,
    this.onLeftEdge,
    this.onRightEdge,
  });

  final MediaCategory category;
  final bool hidden;
  final bool channels;
  final bool compact;
  final Future<void> Function(String categoryId, bool visible) onToggle;
  final FocusNode? focusNode;
  final VoidCallback? onLeftEdge;
  final VoidCallback? onRightEdge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final title = Text(
      category.name,
      maxLines: compact ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: compact ? 12 : null,
        color: hidden ? scheme.onSurfaceVariant : null,
      ),
    );
    final subtitle = category.count > 0
        ? Text(
            channels
                ? l.categoryChannelsCount(category.count)
                : l.categoryTitlesCount(category.count),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: compact ? 11 : null),
          )
        : null;
    // Une seule cible de focus par tuile : celle de `TvFocus`, qui dessine le
    // halo. Le contrôle (case ou interrupteur) reste actif au toucher.
    return TvFocus(
      focusNode: focusNode,
      focusScale: 1.03,
      onActivate: () => onToggle(category.id, hidden),
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowLeft && onLeftEdge != null) {
          onLeftEdge!();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowRight && onRightEdge != null) {
          onRightEdge!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ExcludeFocus(
        child: Material(
          color: scheme.surfaceContainerHighest
              .withValues(alpha: hidden ? 0.12 : 0.35),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: compact
              ? CheckboxListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: !hidden,
                  onChanged: (visible) {
                    if (visible != null) onToggle(category.id, visible);
                  },
                  title: title,
                  subtitle: subtitle,
                )
              : SwitchListTile.adaptive(
                  dense: true,
                  value: !hidden,
                  onChanged: (visible) => onToggle(category.id, visible),
                  title: title,
                  subtitle: subtitle,
                ),
        ),
      ),
    );
  }
}
