import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/error_action_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/status_banner.dart';
import 'package:orbit_3d_flutter/core/widgets/video_loading_state.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

class DelayedPlaybackLoading extends StatefulWidget {
  const DelayedPlaybackLoading({
    super.key,
    required this.onRetry,
    this.delay = const Duration(seconds: 45),
    this.initialChild = const VideoLoadingState(),
  });

  final VoidCallback onRetry;
  final Duration delay;
  final Widget initialChild;

  @override
  State<DelayedPlaybackLoading> createState() => _DelayedPlaybackLoadingState();
}

class _DelayedPlaybackLoadingState extends State<DelayedPlaybackLoading> {
  Timer? _timer;
  bool _delayed = false;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer(widget.delay, () {
      if (mounted) setState(() => _delayed = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_delayed) return widget.initialChild;
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    // Bandeau bas plutôt que page d'erreur : l'indicateur de chargement reste
    // visible, car la lecture peut encore démarrer.
    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.initialChild,
          Align(
            alignment: Alignment.bottomCenter,
            child: StatusBanner(
              icon: Icons.hourglass_bottom_rounded,
              title: l.playbackDelayedTitle,
              message: l.playbackDelayedMessage,
              foregroundColor: scheme.onTertiaryContainer,
              backgroundColor: scheme.tertiaryContainer.withValues(alpha: 0.94),
              actions: [
                OutlinedButton(
                  onPressed: () {
                    setState(() => _delayed = false);
                    _startTimer();
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.onTertiaryContainer,
                    side: BorderSide(color: scheme.onTertiaryContainer),
                  ),
                  child: Text(l.playbackContinueWaiting),
                ),
                ErrorActionFocus(
                  autofocus: true,
                  builder: (context, focusNode) => FilledButton.icon(
                    focusNode: focusNode,
                    onPressed: widget.onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(l.retry),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
