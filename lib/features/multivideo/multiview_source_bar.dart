import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Entrée physique de la TV (HDMI 1, etc.).
class TvInputSource {
  const TvInputSource({required this.id, required this.label});

  final String id;
  final String label;
}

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

Future<bool> launchTvInput(String id) async {
  try {
    return await _tvInputs.invokeMethod<bool>('launch', {'id': id}) ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// Barre défilante au-dessus des tuiles : « Orbit IPTV » (la lecture dans
/// l'appli, sélectionnée) et les sources physiques de la TV.
class MultiViewSourceBar extends StatefulWidget {
  const MultiViewSourceBar({super.key});

  @override
  State<MultiViewSourceBar> createState() => _MultiViewSourceBarState();
}

class _MultiViewSourceBarState extends State<MultiViewSourceBar> {
  List<TvInputSource> _inputs = const [];

  @override
  void initState() {
    super.initState();
    loadTvInputSources().then((inputs) {
      if (mounted) setState(() => _inputs = inputs);
    });
  }

  Future<void> _open(TvInputSource input) async {
    final ok = await launchTvInput(input.id);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossible d’ouvrir ${input.label}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          const Padding(
            padding: EdgeInsets.only(right: 8),
            child: ChoiceChip(
              avatar: Icon(Icons.cast_connected, size: 18),
              label: Text('Orbit IPTV'),
              selected: true,
              onSelected: null,
            ),
          ),
          for (final input in _inputs)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: const Icon(Icons.input, size: 18),
                label: Text(input.label),
                onPressed: () => _open(input),
              ),
            ),
        ],
      ),
    );
  }
}
