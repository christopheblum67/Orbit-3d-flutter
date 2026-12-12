import 'package:material_ui/material_ui.dart';

/// Logo Orbit IPTV affiché en interne (splash, menus, drawer).
///
/// Choisit la variante claire ou sombre selon le thème et ajoute des coins
/// arrondis avec une lueur cyan (`0xFF00F2FE`) lorsque [glow] est activé.
class OrbitLogoIcon extends StatelessWidget {
  const OrbitLogoIcon({super.key, this.size = 48, this.glow = true});

  /// Taille (largeur/hauteur) du logo.
  final double size;

  /// Active la lueur cyan autour du logo.
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.22);
    final iconPath = Theme.of(context).brightness == Brightness.dark
        ? 'assets/icons/orbit_icon_dark.jpg'
        : 'assets/icons/orbit_icon_light.jpg';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: glow
            ? [
                BoxShadow(
                  color: const Color(0xFF00F2FE).withValues(alpha: 0.3),
                  blurRadius: size * 0.6,
                  spreadRadius: size * 0.1,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          iconPath,
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}

/// Titre de barre d'application : logo Orbit (variante selon le thème) suivi
/// du titre de la section.
class OrbitAppBarTitle extends StatelessWidget {
  const OrbitAppBarTitle(this.title, {super.key, this.trailing});

  final String title;

  /// Contenu placé sur la même ligne, après le titre (recherche, tri…).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const OrbitLogoIcon(size: 30, glow: false),
        const SizedBox(width: 10),
        if (trailing == null)
          Flexible(child: Text(title, overflow: TextOverflow.ellipsis))
        else ...[
          Text(title),
          const SizedBox(width: 16),
          Expanded(child: trailing!),
        ],
      ],
    );
  }
}
