import 'package:material_ui/material_ui.dart';

/// Bandeau d'état pleine largeur, posé en bas d'écran au-dessus de la vidéo :
/// icône (ou indicateur d'attente), « titre · message » sur une ou deux
/// lignes, puis les actions éventuelles à droite.
///
/// Remplace les cartes centrées sur voile sombre pour les messages de
/// lecture non fatals (flux instable, démarrage lent…) : la vidéo — ou son
/// indicateur de chargement — reste visible derrière.
class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.foregroundColor,
    this.backgroundColor,
    this.showSpinner = false,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String message;
  final Color? foregroundColor;
  final Color? backgroundColor;
  final bool showSpinner;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bgColor = backgroundColor ??
        scheme.surfaceContainerHighest.withValues(alpha: 0.95);
    final fgColor = foregroundColor ?? scheme.onSurface;

    return Container(
      width: double.infinity,
      // Marge basse supérieure à la marge latérale : le texte reste dans la
      // zone visible d'une TV (surbalayage) et au-dessus du bord de l'écran.
      padding: const EdgeInsets.fromLTRB(32, 14, 32, 26),
      decoration: BoxDecoration(
        color: bgColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Row(
        children: [
          if (showSpinner)
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                color: fgColor,
                strokeWidth: 3,
              ),
            )
          else
            Icon(icon, size: 28, color: fgColor),
          const SizedBox(width: 16),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: title,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: fgColor,
                    ),
                  ),
                  TextSpan(
                    text: '  ·  $message',
                    style: textTheme.bodyLarge?.copyWith(
                      color: fgColor.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          for (final action in actions) ...[
            const SizedBox(width: 12),
            action,
          ],
        ],
      ),
    );
  }
}
