import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/media_action_button.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

class MoviePlaybackActions extends StatelessWidget {
  const MoviePlaybackActions({
    super.key,
    required this.onStart,
    required this.onResume,
    this.onTrailer,
    this.startFocusNode,
    this.resumeFocusNode,
    this.autofocus = true,
  });

  final VoidCallback onStart;
  final VoidCallback? onResume;
  final VoidCallback? onTrailer;
  final FocusNode? startFocusNode;
  final FocusNode? resumeFocusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final isTvLayout = MediaQuery.sizeOf(context).width >= 900;
    return FocusTraversalGroup(
      child: Center(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 16,
          runSpacing: 12,
          children: [
            MediaActionButton(
              focusNode: startFocusNode,
              autofocus: autofocus && onResume == null,
              onPressed: onStart,
              icon: Icons.play_arrow_rounded,
              label: AppLocalizations.of(context).start,
              isTvLayout: isTvLayout,
            ),
            MediaActionButton(
              focusNode: resumeFocusNode,
              autofocus: autofocus && onResume != null,
              onPressed: onResume,
              icon: Icons.replay_rounded,
              label: AppLocalizations.of(context).resumeAction,
              isTvLayout: isTvLayout,
            ),
            if (onTrailer != null)
              MediaActionButton(
                onPressed: onTrailer,
                icon: Icons.play_circle_outline,
                label: AppLocalizations.of(context).detailTrailerAction,
                isTvLayout: isTvLayout,
              ),
          ],
        ),
      ),
    );
  }
}
