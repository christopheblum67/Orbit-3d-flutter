import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/features/player/widgets/subtitle_overlay.dart';
import 'package:orbit_3d_flutter/providers/subtitle_providers.dart';
import 'package:video_player/video_player.dart';

/// Marge sous les sous-titres : ils se collent au bord bas de l'écran, sans
/// réserve pour le bandeau d'information (qui les recouvre quand il s'affiche).
const double kPlayerSubtitleBottomInset = 12;

class PlayerSubtitleOverlay extends ConsumerWidget {
  const PlayerSubtitleOverlay({
    super.key,
    required this.controller,
    this.bottomPadding = kPlayerSubtitleBottomInset,
  });

  final VideoPlayerController controller;
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subtitles = ref.watch(subtitleControllerProvider);
    final bottom = bottomPadding + MediaQuery.viewPaddingOf(context).bottom;
    if (subtitles.hasActiveEmbedded) {
      return EmbeddedSubtitleOverlay(
        cues: subtitles.liveEmbeddedCues,
        bottomPadding: bottom,
      );
    }
    return VideoSubtitleOverlay(
      controller: controller,
      track: subtitles.activeTrack,
      bottomPadding: bottom,
    );
  }
}
