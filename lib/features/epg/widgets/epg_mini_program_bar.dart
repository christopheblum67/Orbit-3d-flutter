import 'package:material_ui/material_ui.dart';

import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/epg_program.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_timeline_controller.dart';

/// Invite sous la frise tant qu'aucune chaîne n'est ciblée.
///
/// Dès qu'une chaîne est ciblée, l'en-tête (`EpgHeadbar`) porte déjà son titre,
/// ses horaires, sa progression et le programme suivant : la barre se retire
/// alors au lieu de répéter les mêmes informations sur 40 px de plus.
class EpgMiniProgramBar extends StatelessWidget {
  final EpgTimelineController controller;
  final Map<String, List<EPGProgram>> epgData;
  final double height;

  const EpgMiniProgramBar({
    super.key,
    required this.controller,
    required this.epgData,
    this.height = 40,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return ValueListenableBuilder<String?>(
      valueListenable: controller.targetedChannel,
      builder: (context, channelName, _) {
        if (channelName != null) return const SizedBox.shrink();
        return Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF13151B) : scheme.surfaceContainer,
            border: Border(
              bottom: BorderSide(
                color: isDark ? Colors.white10 : scheme.outlineVariant,
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.live_tv,
                color: isDark ? Colors.white54 : scheme.onSurfaceVariant,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l.epgSelectChannelHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark ? Colors.white60 : scheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
