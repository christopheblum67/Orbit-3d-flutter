import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Nombre maximal de fiches (acteur / film / série) empilées. Au-delà, la fiche
/// courante est remplacée au lieu d'empiler une page de plus : les parcours
/// acteur → film → acteur → … sans fin gardaient toutes les pages en mémoire.
const int kMaxStackedDetailPages = 5;

const Set<String> _detailPaths = {
  '/actor/detail',
  '/vod/detail',
  '/series/detail',
};

int detailStackDepth(RouteMatchList list) {
  var count = 0;
  for (final match in list.matches) {
    if (match is ImperativeRouteMatch) {
      count += detailStackDepth(match.matches);
    } else {
      final route = match.route;
      if (route is GoRoute && _detailPaths.contains(route.path)) count++;
    }
  }
  return count;
}

extension DetailStackGuard on GoRouter {
  /// Ouvre une fiche en plafonnant la pile à [kMaxStackedDetailPages].
  Future<T?> pushDetail<T extends Object?>(String location, {Object? extra}) {
    final depth = detailStackDepth(routerDelegate.currentConfiguration);
    if (depth >= kMaxStackedDetailPages) {
      return pushReplacement<T>(location, extra: extra);
    }
    return push<T>(location, extra: extra);
  }
}

extension DetailStackGuardContext on BuildContext {
  Future<T?> pushDetail<T extends Object?>(String location, {Object? extra}) =>
      GoRouter.of(this).pushDetail<T>(location, extra: extra);
}
