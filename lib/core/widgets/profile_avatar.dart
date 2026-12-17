import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/avatar_catalog.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_cached_image.dart';
import 'package:orbit_3d_flutter/core/constants/app_constants.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';

const List<ProfileAvatarOption> profileAvatarOptions = [
  ProfileAvatarOption(
    id: 'face',
    icon: Icons.face,
    color: AppConstants.primaryColor,
  ),
  ProfileAvatarOption(
    id: 'rocket',
    icon: Icons.rocket_launch,
    color: AppConstants.tertiaryColor,
  ),
  ProfileAvatarOption(
    id: 'sport',
    icon: Icons.sports_soccer,
    color: AppConstants.secondaryColor,
  ),
  ProfileAvatarOption(
    id: 'film',
    icon: Icons.movie,
    color: Color(0xFF8A72FF),
  ),
  ProfileAvatarOption(
    id: 'music',
    icon: Icons.music_note,
    color: Color(0xFF00CFE8),
  ),
  ProfileAvatarOption(
    id: 'heart',
    icon: Icons.favorite,
    color: Color(0xFFFF6FA8),
  ),
  ProfileAvatarOption(
    id: 'account',
    icon: Icons.account_circle_rounded,
    color: AppConstants.primaryColor,
  ),
  ProfileAvatarOption(
    id: 'smart_toy',
    icon: Icons.smart_toy_rounded,
    color: AppConstants.secondaryColor,
  ),
  ProfileAvatarOption(
    id: 'esports',
    icon: Icons.sports_esports_rounded,
    color: AppConstants.tertiaryColor,
  ),
  ProfileAvatarOption(
    id: 'movie_filter',
    icon: Icons.movie_filter_rounded,
    color: AppConstants.secondaryColor,
  ),
  ProfileAvatarOption(
    id: 'psychology',
    icon: Icons.psychology_rounded,
    color: AppConstants.primaryColor,
  ),
];

class ProfileAvatarOption {
  const ProfileAvatarOption({
    required this.id,
    required this.icon,
    required this.color,
  });

  final String id;
  final IconData icon;
  final Color color;
}

/// Avatar de profil : icône prédéfinie (`icone:<id>`), image distante (URL)
/// ou initiale du prénom en secours. Les anciens avatars orbitaux sont affichés
/// avec l'initiale jusqu'à ce qu'un nouvel avatar soit choisi.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.profile,
    this.size = 64,
    this.showGlow = true,
  });

  static const String avatarIconPrefix = 'icone:';
  static const String legacyOrbitGradientPrefix = 'orbital:';
  static const Color _assetGlowColor = Color(0xFF22D3EE);

  final UserProfile profile;
  final double size;

  /// Halo coloré autour de l'avatar ; à désactiver quand le parent dessine déjà
  /// son propre halo (carte focalisée) pour éviter un double contour.
  final bool showGlow;

  ProfileAvatarOption? _optionForId(String id) {
    for (final option in profileAvatarOptions) {
      if (option.id == id) return option;
    }
    return null;
  }

  String _initial() {
    final name = profile.firstName.trim();
    return name.isNotEmpty ? name[0].toUpperCase() : '?';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = _initial();
    final avatarUrl = profile.avatarUrl.trim();
    final isIconAvatar = avatarUrl.startsWith(avatarIconPrefix);
    final option = isIconAvatar
        ? _optionForId(avatarUrl.substring(avatarIconPrefix.length))
        : null;
    final isLegacyOrbital = avatarUrl.startsWith(legacyOrbitGradientPrefix);
    final isLocalAsset = avatarUrl.startsWith(avatarAssetPrefix);
    final isRemote = avatarUrl.isNotEmpty &&
        !isIconAvatar &&
        !isLegacyOrbital &&
        !isLocalAsset;

    final Widget content;
    if (option != null) {
      content = Icon(option.icon, size: size * 0.5, color: Colors.white);
    } else if (isLocalAsset) {
      content = Image.asset(
        avatarUrl.substring(avatarAssetPrefix.length),
        fit: BoxFit.cover,
        width: size,
        height: size,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stack) => SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [scheme.primary, scheme.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Center(
              child: Text(
                initial,
                style: TextStyle(
                  color: scheme.onPrimary,
                  fontSize: size * 0.42,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      );
    } else if (isRemote) {
      content = OrbitCachedImage(
        imageUrl: avatarUrl,
        fit: BoxFit.cover,
        width: size,
        height: size,
        placeholder: (context, url) => Center(
          child: SizedBox(
            width: size * 0.36,
            height: size * 0.36,
            child: const CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Colors.white70,
            ),
          ),
        ),
        errorWidget: (context, url, error) => Text(
          initial,
          style: TextStyle(
            color: scheme.onPrimary,
            fontSize: size * 0.42,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    } else {
      content = Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w800,
          shadows: const [
            Shadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
      );
    }

    final gradientColors = option != null
        ? <Color>[
            option.color,
            Color.lerp(option.color, Colors.white, 0.25)!,
          ]
        : <Color>[scheme.primary, scheme.secondary];
    // Les illustrations embarquées portent déjà leur anneau cyan et une marge
    // transparente : un fond dégradé ou un halo lavande y ferait une 2e bague.
    final glowColor =
        isLocalAsset ? _assetGlowColor : (option?.color ?? scheme.primary);

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: isLocalAsset
            ? null
            : LinearGradient(
                colors: gradientColors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: glowColor.withValues(alpha: isLocalAsset ? 0.35 : 0.5),
                  blurRadius: size * 0.3,
                  spreadRadius: size * 0.05,
                  offset: Offset(0, size * 0.1),
                ),
              ]
            : null,
      ),
      child: content,
    );
  }
}
