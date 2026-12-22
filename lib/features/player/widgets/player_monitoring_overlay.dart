import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:orbit_3d_flutter/core/widgets/error_action_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/status_banner.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/services/stall_detector.dart';

/// Bandeau non-intrusif affichant l'état du monitoring réseau/stall/cooldown
/// pendant la lecture. Se place au-dessus du player vidéo, en bas d'écran : la
/// vidéo reste visible (ni voile ni carte centrée) et seule une action
/// (« Réessayer ») peut prendre le focus.
class PlayerMonitoringOverlay extends ConsumerWidget {
  const PlayerMonitoringOverlay({
    super.key,
    this.onRetry,
    this.streamUrl,
    this.showStall = true,
  });

  final VoidCallback? onRetry;
  final String? streamUrl;
  final bool showStall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connectivity = ref.watch(connectivityMonitorProvider);
    final stallDetector = ref.watch(stallDetectorProvider);
    final circuitBreaker = ref.watch(hostCircuitBreakerProvider);

    final host = streamUrl != null ? Uri.tryParse(streamUrl!)?.host : null;
    final isInCooldown = host != null && circuitBreaker.isInCooldown(host);

    final isStalling = showStall && stallDetector.isStalling;
    final showOverlay = !connectivity.isOnline || isStalling || isInCooldown;

    if (!showOverlay) return const SizedBox.shrink();

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: isStalling && connectivity.isOnline && !isInCooldown,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.4),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: Column(
              key: ValueKey(
                'overlay_${connectivity.isOnline}_${isStalling}_$isInCooldown',
              ),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!connectivity.isOnline)
                  _buildNetworkOfflineBanner(context, ref),
                if (isStalling && connectivity.isOnline && !isInCooldown)
                  _buildStallingBanner(context, stallDetector.stallKind),
                if (isInCooldown)
                  _buildCooldownBanner(
                    context,
                    circuitBreaker.remainingCooldown(host).inSeconds,
                    autofocus: connectivity.isOnline,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNetworkOfflineBanner(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return StatusBanner(
      icon: Icons.wifi_off_rounded,
      title: l.networkDisconnected,
      message: l.connectionCheckInternet,
      actions: [if (onRetry != null) _retryAction(l.retry, autofocus: true)],
      foregroundColor: scheme.onErrorContainer,
      backgroundColor: scheme.errorContainer.withValues(alpha: 0.94),
    );
  }

  Widget _buildStallingBanner(BuildContext context, StallKind kind) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    // Le message nomme la CAUSE mesurée, pas une supposition. Dire
    // « connexion instable » pour un flux dont le tampon est rempli (28 s
    // relevés) alors que la position reste bloquée envoie l'utilisateur
    // debugger sa box alors que le réseau fonctionne : c'est la lecture qui
    // bloque, très souvent sur une piste trop lourde pour l'appareil.
    final (title, message) = switch (kind) {
      StallKind.notStarted => (
          l.unstableConnection,
          l.playerStreamNotStarting,
        ),
      StallKind.frozen => (
          l.unstableConnection,
          l.playerStreamFrozen,
        ),
      StallKind.buffering => (
          l.unstableConnection,
          l.playerStreamRecovering,
        ),
      StallKind.none => (
          l.unstableConnection,
          l.playerStreamRecovering,
        ),
    };
    return StatusBanner(
      icon: Icons.wifi_tethering_rounded,
      title: title,
      message: message,
      showSpinner: true,
      foregroundColor: scheme.onTertiaryContainer,
      backgroundColor: scheme.tertiaryContainer.withValues(alpha: 0.94),
    );
  }

  Widget _buildCooldownBanner(BuildContext context, int seconds,
      {required bool autofocus,}) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return StatusBanner(
      icon: Icons.security_rounded,
      title: l.serverProtectedAntiLeech,
      message: l.playerCooldown(seconds),
      // Sans action, l'utilisateur restait bloqué 90 s(full) sans lever le
      // cooldown : le cooldown est un anti-rebond, pas une sanction.
      actions: [
        if (onRetry != null) _retryAction(l.retry, autofocus: autofocus),
      ],
      foregroundColor: scheme.onErrorContainer,
      backgroundColor: scheme.errorContainer.withValues(alpha: 0.94),
    );
  }

  Widget _retryAction(String label, {required bool autofocus}) {
    return ErrorActionFocus(
      autofocus: autofocus,
      builder: (context, focusNode) => FilledButton.icon(
        focusNode: focusNode,
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded),
        label: Text(label),
      ),
    );
  }
}
