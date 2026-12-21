import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/utils/image_cache_config.dart';

/// Wrapper `CachedNetworkImage` avec configuration de cache bornée par défaut.
///
/// - Disque : 8000 objets / 300 Mo max (`OrbitCacheManager`) + TTL 30 jours
/// - Placeholder/error centralisés pour cohérence UX.
class CachedImage extends StatelessWidget {
  const CachedImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.errorWidget,
    this.memCacheWidth,
    this.memCacheHeight,
    this.fadeInDuration = const Duration(milliseconds: 200),
    this.fadeOutDuration = const Duration(milliseconds: 100),
    this.filterQuality = FilterQuality.medium,
    this.httpHeaders,
  });

  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget Function(BuildContext, String)? placeholder;
  final Widget Function(BuildContext, String, Object)? errorWidget;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;
  final FilterQuality filterQuality;
  final Map<String, String>? httpHeaders;

  @override
  Widget build(BuildContext context) {
    if (imageUrl.isEmpty) {
      return errorWidget?.call(context, imageUrl, Exception('Empty URL')) ??
          const SizedBox.shrink();
    }

    final cacheKey = imageUrlForDecodeWidth(imageUrl, memCacheWidth);
    final fetchUrl = imageFetchUrlForDecodeWidth(imageUrl, memCacheWidth);
    return CachedNetworkImage(
      imageUrl: fetchUrl,
      cacheKey: fetchUrl == cacheKey ? null : cacheKey,
      width: width,
      height: height,
      fit: fit,
      placeholder: placeholder ??
          (context, url) => const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
      errorWidget: errorWidget ??
          (context, url, error) => const Icon(
                Icons.broken_image,
                color: Colors.grey,
                size: 32,
              ),
      memCacheWidth: memCacheWidth,
      memCacheHeight: memCacheHeight,
      httpHeaders: httpHeaders,
      fadeInDuration: fadeInDuration,
      fadeOutDuration: fadeOutDuration,
      filterQuality: filterQuality,
      // Instance partagée : `Config` était reconstruite à chaque `build`.
      // Même clé disque `orbit_image_cache`, donc aucun changement de cache.
      cacheManager: OrbitCacheManager.shared,
    );
  }
}
