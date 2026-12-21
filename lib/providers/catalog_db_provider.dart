import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';
import 'package:orbit_3d_flutter/core/utils/catalog_diagnostic.dart';

/// Suit [CatalogDb.revision] : change à chaque catalogue réécrit en base.
class _CatalogDbRevision extends Notifier<int> {
  @override
  int build() {
    void listener() => state = CatalogDb.revision.value;
    CatalogDb.revision.addListener(listener);
    ref.onDispose(() => CatalogDb.revision.removeListener(listener));
    return CatalogDb.revision.value;
  }
}

final catalogDbRevisionProvider =
    NotifierProvider<_CatalogDbRevision, int>(_CatalogDbRevision.new);
final catalogDatabaseProvider = Provider<CatalogDb>((ref) => CatalogDb.instance);

/// Clé d'abonnement sous laquelle le catalogue [kind] peut être lu en base,
/// ou `null` quand le chemin SQLite n'est pas utilisable : playlist M3U,
/// base indisponible ou catalogue pas encore écrit. Les profils filtrés
/// exigent une génération contenant les classifications parentales complètes.
final catalogDbKeyProvider =
    FutureProvider.family<String?, CatalogKind>((ref, kind) async {
  ref.watch(catalogDbRevisionProvider);
  final sub = ref.watch(activeSubscriptionProvider);
  if (sub == null || sub.type == SubscriptionType.m3u) return null;
  final filter = ref.watch(contentFilterProvider);
  final api = ref.watch(apiServiceProvider);
  final db = ref.watch(catalogDatabaseProvider);
  final key = await traceCatalogStep(
    kind.name,
    'database_subscription_key',
    api.resolveSubscriptionCacheKey,
  );
  if (key == null) return null;
  if (!db.isAvailable) return null;
  return traceCatalogStep(kind.name, 'database_lookup', () async {
    final available = filter.isPermissive
        ? await db.hasData(kind, key)
        : await db.hasClassifiedData(kind, key);
    return available ? key : null;
  });
});

String catalogSetSignature(Set<String>? values) {
  if (values == null) return 'null';
  return jsonEncode(values.toList()..sort());
}

/// Liste paginée : charge [pageSize] éléments à la fois et notifie via
/// [onChange]. Les réponses d'une génération périmée sont ignorées.
class CatalogPager<T> {
  CatalogPager({
    required this.fetch,
    required this.onChange,
    this.fetchAfter,
    this.pageSize = 72,
    this.maxItems,
    this.diagnosticKind,
  });

  final Future<List<T>> Function(int limit, int offset) fetch;
  final Future<List<T>> Function(int limit, T? after)? fetchAfter;
  final void Function() onChange;
  final int pageSize;

  /// Plafond optionnel du nombre total d'éléments (ex. « Nouveautés »).
  final int? maxItems;
  final String? diagnosticKind;

  final List<T> items = <T>[];
  bool done = false;
  bool loading = false;

  /// `false` tant que la première page n'est pas arrivée : permet d'afficher
  /// un indicateur de chargement plutôt qu'un faux « aucun résultat ».
  bool loaded = false;
  int _generation = 0;
  final Completer<void> _firstPage = Completer<void>();

  /// Se complète quand la première page est disponible. Les requêtes
  /// secondaires (compteurs de catégories…) l'attendent : la connexion SQLite
  /// est unique, et un comptage de plusieurs secondes émis avant la première
  /// page la retardait d'autant (5,1 s mesurés sur la TV).
  Future<void> get firstPageReady => _firstPage.future;

  /// Préremplit la liste avec une première page déjà connue : affichage
  /// immédiat, la suite se charge à partir du dernier élément.
  void seed(List<T> page) {
    _generation++;
    items
      ..clear()
      ..addAll(page);
    done = page.length < pageSize || (maxItems != null && page.length >= maxItems!);
    loading = false;
    loaded = true;
    if (!_firstPage.isCompleted) _firstPage.complete();
  }

  /// Première page à mémoriser pour un retour rapide sur cette vue.
  List<T> firstPage() => List<T>.of(items.take(pageSize));

  Future<void> reset() async {
    _generation++;
    items.clear();
    done = false;
    loading = false;
    loaded = false;
    await loadMore();
  }

  Future<void> loadMore() async {
    if (loading || done) return;
    loading = true;
    final gen = _generation;
    final limit = maxItems == null
        ? pageSize
        : (maxItems! - items.length).clamp(1, pageSize);
    Future<List<T>> fetchPage() => fetchAfter != null
        ? fetchAfter!(limit, items.isEmpty ? null : items.last)
        : fetch(limit, items.length);
    final page = diagnosticKind != null && items.isEmpty
        ? await traceCatalogStep(diagnosticKind!, 'first_page', fetchPage)
        : await fetchPage();
    if (gen != _generation) return;
    items.addAll(page);
    if (page.length < limit) done = true;
    if (maxItems != null && items.length >= maxItems!) done = true;
    loading = false;
    loaded = true;
    if (!_firstPage.isCompleted) _firstPage.complete();
    onChange();
  }

  void invalidate() => _generation++;
}
