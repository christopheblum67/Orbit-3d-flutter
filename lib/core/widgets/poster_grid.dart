import 'package:flutter/material.dart';
import 'package:orbit_3d_flutter/core/utils/device_type.dart';

/// Grille d'affiches commune (films, séries, favoris, recommandations…).
///
/// TV : 5 colonnes fixes. Téléphone / tablette : cartes de 125 dp maximum, soit
/// 3 colonnes en portrait. Ratio 0,67 (affiche 2:3) : le titre est incrusté
/// sur le poster, il n'y a plus de zone de texte sous la carte.
SliverGridDelegate posterGridDelegate(BuildContext context) {
  if (context.isTv) {
    return const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 5,
      childAspectRatio: 0.67,
      crossAxisSpacing: 20,
      mainAxisSpacing: 20,
    );
  }
  return const SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 125,
    childAspectRatio: 0.67,
    crossAxisSpacing: 8,
    mainAxisSpacing: 8,
  );
}
