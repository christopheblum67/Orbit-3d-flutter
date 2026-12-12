import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide AsyncResult;
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';
import 'package:orbit_3d_flutter/core/services/screen_awake_manager.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/device_profile_provider.dart';
import 'package:orbit_3d_flutter/core/hardware/hardware_detector.dart';
import 'package:orbit_3d_flutter/core/hardware/player_config.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/features/multivideo/multiview_source_bar.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_search_field.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

/// Accent de marque, partagé avec le reste de l'application.
const Color _kAccent = Color(0xFF00CFE8);

final multiViewHardwareProvider = FutureProvider<HardwareSpecs>(
  (ref) => HardwareDetectorService.analyze(),
);

/// Dimensions (colonnes, lignes) de la grille multi-vue pour [count] flux.
///
/// La grille remplit **tout** l'espace disponible : chaque cellule a le même
/// poids (`Expanded`). C'est précisément ce qu'un `GridView` à
/// `childAspectRatio` fixe ne savait pas faire — il occupait la hauteur
/// dictée par le ratio, laissant le bas de l'écran vide.
///
/// - 1 flux  → 1×1
/// - 2 flux  → 2×1 en paysage, 1×2 en portrait
/// - 3 ou 4  → 2×2
({int columns, int rows}) multiViewGridDimensions(
  int count, {
  required bool landscape,
}) {
  if (count <= 1) return (columns: 1, rows: 1);
  if (count == 2) {
    return landscape ? (columns: 2, rows: 1) : (columns: 1, rows: 2);
  }
  return (columns: 2, rows: 2);
}

class MultiVideoScreen extends ConsumerStatefulWidget {
  const MultiVideoScreen({super.key});

  @override
  ConsumerState<MultiVideoScreen> createState() => MultiVideoScreenState();
}

class MultiVideoScreenState extends ConsumerState<MultiVideoScreen> {
  /// Emplacements de diffusion (2 au minimum, vides au départ). Une entrée TV
  /// est représentée par un pseudo-canal `tvinput://<id>`.
  final List<Channel?> _slots = [null, null];
  List<TvInputSource> _inputs = const [];

  List<Channel> get _selectedChannels =>
      _slots.whereType<Channel>().toList(growable: false);

  @override
  void initState() {
    super.initState();
    loadTvInputSources().then((inputs) {
      if (mounted) setState(() => _inputs = inputs);
    });
  }

  /// Index de la tuile dont le son est actif.
  ///
  /// Toutes les tuiles jouent en continu (« simultanément »), mais une seule
  /// porte le son : sans cela, quatre flux parlaient en même temps.
  int _activeIndex = 0;
  Future<void> _startupQueue = Future<void>.value();

  /// Le décodeur matériel de certaines TV (Realtek) n'existe qu'en un seul
  /// exemplaire : un second lecteur matériel le « récupère » et fait échouer le
  /// premier. Seule la 1re tuile garde le décodeur matériel, les autres
  /// passent en décodage logiciel (mode 2).
  Future<void> _waitForStartup(int index) {
    final profile = ref.read(deviceProfileProvider);
    final turn = _startupQueue.then(
      (_) => PlayerProfileService.pushForDevice(
        profile,
        decoderModeOverride: index == 0 ? null : 2,
      ),
    );
    _startupQueue = turn.then(
      (_) => Future<void>.delayed(const Duration(milliseconds: 150)),
      onError: (Object _, StackTrace __) =>
          Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    return turn;
  }

  /// Libère tous les lecteurs (appelé par la gestion du bouton retour).
  void disposeAllControllers() {
    if (_selectedChannels.isEmpty) return;
    setState(() {
      _slots
        ..clear()
        ..addAll([null, null]);
      _activeIndex = 0;
    });
  }

  bool _isSelected(Channel channel) =>
      _selectedChannels.any((c) => c.id == channel.id);

  void _removeChannel(Channel channel) {
    final index = _slots.indexWhere((c) => c?.id == channel.id);
    if (index < 0) return;
    setState(() {
      _slots[index] = null;
      while (_slots.length > 2 && _slots.last == null) {
        _slots.removeLast();
      }
      if (_slots[_activeIndex.clamp(0, _slots.length - 1)] == null) {
        final first = _slots.indexWhere((c) => c != null);
        _activeIndex = first < 0 ? 0 : first;
      }
    });
  }

  /// Place [channel] dans l'emplacement [slot] (remplace l'existant).
  void _assignSlot(int slot, Channel channel) {
    final existing = _slots.indexWhere((c) => c?.id == channel.id);
    if (existing == slot) return;
    if (existing >= 0) {
      HapticFeedback.mediumImpact();
      return;
    }
    setState(() {
      _slots[slot] = channel;
      if (_slots.whereType<Channel>().length == 1) _activeIndex = slot;
    });
  }

  void _toggleChannel(Channel channel, int maxStreams) {
    if (_isSelected(channel)) {
      _removeChannel(channel);
      return;
    }
    var slot = _slots.indexWhere((c) => c == null);
    if (slot < 0) {
      if (_slots.length >= maxStreams) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  AppLocalizations.of(context).multiMaxStreams(maxStreams),),),
        );
        return;
      }
      _slots.add(null);
      slot = _slots.length - 1;
    }
    _assignSlot(slot, channel);
  }

  void _clearAll() {
    setState(() {
      _slots
        ..clear()
        ..addAll([null, null]);
      _activeIndex = 0;
    });
  }

  Future<void> _openPicker(
    List<Channel> channels,
    int maxStreams, {
    int? slot,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF161A22)
          : Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        final l = AppLocalizations.of(sheetContext);
        return _ChannelPickerSheet(
          title: l.addChannel,
          hint: l.searchChannel,
          closeLabel: l.close,
          channels: channels,
          isSelected: _isSelected,
          canAddMore: () =>
              slot != null || _slots.any((c) => c == null) || _slots.length < maxStreams,
          onToggle: (channel) {
            if (slot == null) {
              _toggleChannel(channel, maxStreams);
              return;
            }
            _assignSlot(slot, channel);
            Navigator.of(sheetContext).pop();
          },
        );
      },
    );
  }

  AppBar _buildAppBar(
    BuildContext context, {
    required String title,
    List<Channel> channels = const [],
    int maxStreams = 0,
  }) {
    final l = AppLocalizations.of(context);
    return AppBar(
      leading: GoRouter.of(context).canPop()
          ? IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => GoRouter.of(context).pop(),
            )
          : null,
      title: Text(title),
      actions: [
        if (_selectedChannels.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.remove_circle_outline),
            tooltip: l.removeAll,
            onPressed: _clearAll,
          ),
        if (maxStreams > 0)
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: l.addChannel,
            onPressed: channels.isEmpty
                ? null
                : () => _openPicker(channels, maxStreams),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final profile = ref.watch(currentProfileProvider);
    ref.listen(currentProfileProvider, (previous, next) {
      if (previous?.id != next?.id || next?.multiTvEnabled == false) {
        disposeAllControllers();
      }
    });
    if (profile?.multiTvEnabled == false) {
      return Scaffold(
        appBar: _buildAppBar(context, title: l.multiVideo),
        body: Center(
          child: Text(
            l.multiDisabledProfile,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    ref.listen(deviceProfileProvider, (previous, next) {
      if (previous == next) return;
      disposeAllControllers();
    });
    final channelsAsync = ref.watch(liveChannelsProvider);
    final deviceProfile = ref.watch(deviceProfileProvider);
    final hardware = ref.watch(multiViewHardwareProvider);
    if (hardware.isLoading) {
      return Scaffold(
        appBar: _buildAppBar(context, title: l.multiVideo),
        body: LoadingState(message: l.multiAnalyzingDevice),
      );
    }
    if (hardware.hasError) {
      return Scaffold(
        appBar: _buildAppBar(context, title: l.multiVideo),
        body: ErrorState(
          icon: Icons.error_outline,
          title: l.multiDeviceAnalysisFailed,
          message: userFriendlyError(hardware.error!),
          onRetry: () => ref.invalidate(multiViewHardwareProvider),
        ),
      );
    }
    final maxStreams = hardware.requireValue.safeMaxMultiView(deviceProfile);

    if (maxStreams <= 0) {
      return Scaffold(
        appBar: _buildAppBar(context, title: l.multiVideo),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              l.multiDisabledEconomy,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final channels = channelsAsync.value ?? const <Channel>[];

    return Scaffold(
      appBar: _buildAppBar(
        context,
        title: l.multiVideo,
        channels: channels,
        maxStreams: maxStreams,
      ),
      body: channelsAsync.when(
        loading: () => LoadingState(message: l.browseLoading),
        error: (err, _) => ErrorState(
          icon: Icons.live_tv_outlined,
          title: l.channelsUnavailable,
          message: userFriendlyError(err),
          onRetry: () => ref.invalidate(liveChannelsAllProvider),
        ),
        data: (channels) => _buildBody(context, channels, maxStreams),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<Channel> channels,
    int maxStreams,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final landscape = constraints.maxWidth >= constraints.maxHeight;
        final dims = multiViewGridDimensions(
          _slots.length,
          landscape: landscape,
        );
        final width = constraints.maxWidth / dims.columns;
        final height = constraints.maxHeight / dims.rows;
        return Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Colors.black)),
            for (var index = 0; index < _slots.length; index++)
              Positioned(
                key: ValueKey<String>(_slots[index]?.id ?? 'slot-$index'),
                left: (index % dims.columns) * width,
                top: (index ~/ dims.columns) * height,
                width: width,
                height: height,
                child: Column(
                  children: [
                    SlotSourceBar(
                      inputs: _inputs,
                      currentUrl: _slots[index]?.streamUrl,
                      onPickIptv: () =>
                          _openPicker(channels, maxStreams, slot: index),
                      onPickInput: (input) => _assignInput(index, input),
                    ),
                    Expanded(child: _buildCell(index, channels, maxStreams)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  void _assignInput(int slot, TvInputSource input) {
    _assignSlot(
      slot,
      Channel(
        id: 'tvinput:${input.id}',
        name: input.label,
        logoUrl: '',
        streamUrl: '$kTvInputScheme${input.id}',
        group: '',
      ),
    );
  }

  Widget _buildCell(int index, List<Channel> channels, int maxStreams) {
    final channel = _slots[index];
    if (channel == null) {
      return Center(
        child: FilledButton.icon(
          autofocus: index == 0,
          onPressed: channels.isEmpty
              ? null
              : () => _openPicker(channels, maxStreams, slot: index),
          style: FilledButton.styleFrom(backgroundColor: _kAccent),
          icon: const Icon(Icons.add_rounded, color: Colors.black),
          label: Text(
            AppLocalizations.of(context).addChannel,
            style: const TextStyle(color: Colors.black),
          ),
        ),
      );
    }
    if (channel.streamUrl.startsWith(kTvInputScheme)) {
      return TvInputTile(
        key: ValueKey<String>(channel.id),
        inputId: channel.streamUrl.substring(kTvInputScheme.length),
        title: channel.name,
        active: index == _activeIndex,
        onActivate: () => setState(() => _activeIndex = index),
        onRemove: () => _removeChannel(channel),
      );
    }
    return VideoTile(
      key: ValueKey<String>(channel.id),
      index: index,
      url: channel.streamUrl,
      waitForStartup: _waitForStartup,
      title: channel.name,
      active: index == _activeIndex,
      onActivate: () => setState(() => _activeIndex = index),
      onRemove: () => _removeChannel(channel),
    );
  }
}

/// Feuille de sélection des chaînes : recherche + liste cochable.
///
/// Remplace la barre de `FilterChip` de 120 px qui listait toutes les chaînes
/// en vrac, sans recherche ni indication de sélection, et consommait une bande
/// d'écran fixe au détriment de la vidéo.
class _ChannelPickerSheet extends StatefulWidget {
  const _ChannelPickerSheet({
    required this.title,
    required this.hint,
    required this.closeLabel,
    required this.channels,
    required this.isSelected,
    required this.canAddMore,
    required this.onToggle,
  });

  final String title;
  final String hint;
  final String closeLabel;
  final List<Channel> channels;
  final bool Function(Channel) isSelected;
  final bool Function() canAddMore;
  final void Function(Channel) onToggle;

  @override
  State<_ChannelPickerSheet> createState() => _ChannelPickerSheetState();
}

class _ChannelPickerSheetState extends State<_ChannelPickerSheet> {
  final _controller = TextEditingController();
  final _firstChannelFocus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _firstChannelFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    final height = (media.size.height - media.viewInsets.bottom) * 0.75;
    final query = _controller.text.trim().toLowerCase();
    final channels = query.isEmpty
        ? widget.channels
        : widget.channels
            .where((c) => c.name.toLowerCase().contains(query))
            .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.brightness == Brightness.dark
                    ? Colors.white24
                    : scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TvFocus(
                    onActivate: () => Navigator.of(context).pop(),
                    child: ExcludeFocus(
                      child: IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: widget.closeLabel,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DpadSearchField(
                controller: _controller,
                hint: widget.hint,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                onNavigateDown: () {
                  if (channels.isNotEmpty) _firstChannelFocus.requestFocus();
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: channels.isEmpty
                  ? Center(
                      child:
                          Text(AppLocalizations.of(context).liveNoChannelFound),)
                  : ListView.builder(
                      itemCount: channels.length,
                      itemBuilder: (context, index) {
                        final channel = channels[index];
                        final selected = widget.isSelected(channel);
                        return TvFocus(
                          key: ValueKey(channel.id),
                          focusNode: index == 0 ? _firstChannelFocus : null,
                          onActivate: () {
                            widget.onToggle(channel);
                            setState(() {});
                          },
                          child: ExcludeFocus(child: ListTile(
                            selected: selected,
                            leading: Icon(
                              Icons.live_tv_outlined,
                              color: selected ? scheme.primary : null,
                            ),
                            title: Text(
                              channel.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: channel.groupLabel.isEmpty
                                ? null
                                : Text(
                                    channel.groupLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                            trailing: Icon(
                              selected
                                  ? Icons.check_circle
                                  : Icons.add_circle_outline,
                              color: selected
                                  ? scheme.primary
                                  : (widget.canAddMore()
                                      ? null
                                      : (scheme.brightness == Brightness.dark
                                          ? Colors.white24
                                          : scheme.onSurface
                                              .withValues(alpha: 0.38))),
                            ),
                            onTap: () {
                              widget.onToggle(channel);
                              setState(() {});
                            },
                          ),),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tuile vidéo d'un flux.
///
/// Toutes les tuiles **jouent** ; seule la tuile [active] émet du son. Taper une
/// tuile la rend active (son), ce qui répond au besoin « son uniquement sur
/// l'affichage en cours » sans couper l'image des autres flux.
class VideoTile extends StatefulWidget {
  const VideoTile({
    super.key,
    required this.index,
    required this.url,
    required this.waitForStartup,
    required this.title,
    required this.active,
    required this.onActivate,
    required this.onRemove,
  });

  final int index;
  final String url;

  final Future<void> Function(int index) waitForStartup;
  final String title;
  final bool active;
  final VoidCallback onActivate;
  final VoidCallback onRemove;

  @override
  State<VideoTile> createState() => _VideoTileState();
}

class _VideoTileState extends State<VideoTile> {
  VideoPlayerController? _controller;
  Future<AsyncResult<void>>? _pendingDisposal;
  Timer? _startupTimer;
  int _generation = 0;
  bool _failed = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    if (widget.index == 0) {
      _load();
    } else {
      _startupTimer = Timer(
        Duration(milliseconds: widget.index * 250),
        _load,
      );
    }
  }

  @override
  void didUpdateWidget(VideoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _startupTimer?.cancel();
      _startupTimer = null;
      _load();
    } else if (oldWidget.active != widget.active) {
      _applyVolume();
    }
  }

  /// Applique le volume instantanément sans recharger le flux vidéo.
  void _applyVolume() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    unawaited(
      safeAsync<void>(
        () => controller.setVolume(widget.active ? 1.0 : 0.0),
        context: 'MultiVideoScreen._VideoTileState.volume',
      ),
    );
  }

  Future<void> _load() async {
    final gen = ++_generation;
    _failed = false;
    final old = _controller;
    _controller = null;
    ScreenAwakeManager.instance.setActive(this, false);
    if (old != null) {
      old.removeListener(_onControllerUpdate);
      _pendingDisposal = safeAsync<void>(
        old.dispose,
        context: 'MultiVideoScreen._VideoTileState.dispose',
      );
    }
    final disposal = await _pendingDisposal;
    if (!mounted || gen != _generation) return;
    if (disposal?.isFailure == true) {
      setState(() => _failed = true);
      return;
    }

    final startup = await safeAsync<void>(
      () => widget.waitForStartup(widget.index),
      context: 'MultiVideoScreen._VideoTileState.configure',
    );

    if (!mounted || gen != _generation) return;
    if (startup.isFailure) {
      setState(() => _failed = true);
      return;
    }

    final uri = safeSync<Uri>(
      () => Uri.parse(widget.url),
      context: 'MultiVideoScreen._VideoTileState.url',
    );
    if (uri.isFailure) {
      setState(() => _failed = true);
      return;
    }

    final controller = VideoPlayerController.networkUrl(
      uri.getOrThrow(),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;
    controller.addListener(_onControllerUpdate);
    final result = await safeAsync<void>(
      () async {
        await controller.initialize();
        if (!mounted || gen != _generation || controller.value.hasError) {
          return;
        }
        await controller.setVolume(widget.active ? 1.0 : 0.0);
        if (!mounted || gen != _generation) return;
        await controller.play();
      },
      context: 'MultiVideoScreen._VideoTileState.load',
    );
    if (result.isFailure ||
        controller.value.hasError ||
        !mounted ||
        gen != _generation) {
      if (_controller == controller) {
        _controller = null;
        ScreenAwakeManager.instance.setActive(this, false);
        controller.removeListener(_onControllerUpdate);
        _pendingDisposal = safeAsync<void>(
          controller.dispose,
          context: 'MultiVideoScreen._VideoTileState.dispose',
        );
        await _pendingDisposal;
      }
      if (mounted && gen == _generation) setState(() => _failed = true);
      return;
    }
    if (mounted) setState(() {});
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    final controller = _controller;
    ScreenAwakeManager.instance.setActive(
      this,
      controller != null &&
          controller.value.isPlaying &&
          !controller.value.hasError,
    );
    if (controller == null || !controller.value.hasError) return;
    if (_failed) return;
    setState(() => _failed = true);
    _controller = null;
    controller.removeListener(_onControllerUpdate);
    _pendingDisposal = Future<AsyncResult<void>>.delayed(
      Duration.zero,
      () => safeAsync<void>(
        controller.dispose,
        context: 'MultiVideoScreen._VideoTileState.disposeFailed',
      ),
    );
  }

  @override
  void dispose() {
    ScreenAwakeManager.instance.setActive(this, false);
    _generation++;
    _startupTimer?.cancel();
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_onControllerUpdate);
      unawaited(
        safeAsync<void>(
          controller.dispose,
          context: 'MultiVideoScreen._VideoTileState.dispose',
        ),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.select ||
                  event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.gameButtonA ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onActivate();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onActivate,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: Colors.black, child: _buildVideo()),
              if (widget.active || _focused)
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: _focused ? Colors.white : _kAccent,
                        width: _focused ? 5 : 3,
                      ),
                    ),
                  ),
                ),
              // Nom de la chaîne (bas-gauche)
              Positioned(
                left: 8,
                right: 56,
                bottom: 8,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ),
                ),
              ),
              // Indicateur son (haut-gauche) : la tuile active porte le son.
              Positioned(
                left: 8,
                top: 8,
                child: Tooltip(
                  message: l.activeAudio,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        widget.active ? Icons.volume_up : Icons.volume_off,
                        size: 16,
                        color: widget.active ? _kAccent : Colors.white54,
                      ),
                    ),
                  ),
                ),
              ),
              // Retirer cette tuile (haut-droite)
              Positioned(
                right: 4,
                top: 4,
                child: Tooltip(
                  message: l.removeChannel,
                  child: TvFocus(
                    onActivate: widget.onRemove,
                    child: ExcludeFocus(
                      child: IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        color: Colors.white,
                        onPressed: widget.onRemove,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),);
  }

  Widget _buildVideo() {
    final controller = _controller;
    final l = AppLocalizations.of(context);
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l.playbackUnavailableTitle,
              style: const TextStyle(color: Colors.white),
            ),
            TextButton(
              autofocus: true,
              onPressed: () {
                setState(() {
                  _failed = false;
                });
                _load();
              },
              child: Text(l.retry),
            ),
          ],
        ),
      );
    }
    if (controller != null && controller.value.isInitialized) {
      // `contain` et non `cover` : on remplit toute la cellule mais on ne rogne
      // jamais le flux (une chaîne d'info en 4:3 ne doit pas perdre ses bords).
      return Center(
        child: AspectRatio(
          aspectRatio: controller.value.aspectRatio,
          child: VideoPlayer(controller),
        ),
      );
    }
    return const Center(child: OrbitDelayedLoadingIndicator());
  }
}
