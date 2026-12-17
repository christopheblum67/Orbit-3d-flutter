import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

/// Entrée physique de la TV (HDMI 1, etc.).
class TvInputSource {
  const TvInputSource({required this.id, required this.label});

  final String id;
  final String label;
}

const String kTvInputScheme = 'tvinput://';

const MethodChannel _tvInputs = MethodChannel('orbit/tv_inputs');

Future<List<TvInputSource>> loadTvInputSources() async {
  try {
    final raw = await _tvInputs.invokeListMethod<Map<Object?, Object?>>('list');
    return [
      for (final item in raw ?? const <Map<Object?, Object?>>[])
        TvInputSource(
          id: item['id']! as String,
          label: item['label']! as String,
        ),
    ];
  } on PlatformException {
    return const [];
  } on MissingPluginException {
    return const [];
  }
}

/// Barre défilante propre à un emplacement : « Orbit IPTV » (choix d'une
/// chaîne de l'appli) ou une entrée physique de la TV (HDMI…).
class SlotSourceBar extends StatelessWidget {
  const SlotSourceBar({
    super.key,
    required this.inputs,
    required this.currentUrl,
    required this.onPickIptv,
    required this.onPickInput,
  });

  final List<TvInputSource> inputs;
  final String? currentUrl;
  final VoidCallback onPickIptv;
  final ValueChanged<TvInputSource> onPickInput;

  @override
  Widget build(BuildContext context) {
    final url = currentUrl;
    final isInput = url != null && url.startsWith(kTvInputScheme);
    return SizedBox(
      height: 48,
      // Fondu à droite : la barre défile, les pastilles ne sont plus coupées net.
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          colors: [Colors.black, Colors.black, Colors.transparent],
          stops: [0, 0.9, 1],
        ).createShader(rect),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar: const Icon(Icons.cast_connected, size: 18),
                label: Text(AppLocalizations.of(context).appTitle),
                selected: url != null && !isInput,
                onSelected: (_) => onPickIptv(),
              ),
            ),
            for (final input in inputs)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  avatar: const Icon(Icons.input, size: 18),
                  label: Text(input.label),
                  selected: url == '$kTvInputScheme${input.id}',
                  onSelected: (_) => onPickInput(input),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Affiche une entrée physique de la TV via une vue native `TvView`.
class TvInputTile extends StatelessWidget {
  const TvInputTile({
    super.key,
    required this.inputId,
    required this.title,
    required this.active,
    required this.onActivate,
    required this.onRemove,
  });

  final String inputId;
  final String title;
  final bool active;
  final VoidCallback onActivate;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    const viewType = 'orbit/tv_input_view';
    final params = <String, Object?>{
      'id': inputId,
      'volume': active ? 1.0 : 0.0,
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        PlatformViewLink(
          // La clé inclut le volume : il n'est appliqué qu'à la création.
          key: ValueKey<String>('$inputId-$active'),
          viewType: viewType,
          surfaceFactory: (context, controller) => AndroidViewSurface(
            controller: controller as AndroidViewController,
            gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
            hitTestBehavior: PlatformViewHitTestBehavior.transparent,
          ),
          onCreatePlatformView: (p) {
            return PlatformViewsService.initExpensiveAndroidView(
              id: p.id,
              viewType: viewType,
              layoutDirection: TextDirection.ltr,
              creationParams: params,
              creationParamsCodec: const StandardMessageCodec(),
              onFocus: () => p.onFocusChanged(true),
            )
              ..addOnPlatformViewCreatedListener(p.onPlatformViewCreated)
              ..create();
          },
        ),
        Positioned(
          left: 8,
          bottom: 8,
          child: Text(title, style: const TextStyle(color: Colors.white)),
        ),
        Positioned(
          right: 4,
          top: 4,
          child: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: onRemove,
          ),
        ),
        Positioned(
          right: 4,
          bottom: 4,
          child: IconButton(
            icon: Icon(
              active ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              color: Colors.white,
            ),
            onPressed: onActivate,
          ),
        ),
      ],
    );
  }
}
