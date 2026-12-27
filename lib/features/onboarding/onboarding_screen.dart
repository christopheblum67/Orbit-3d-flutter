import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:orbit_3d_flutter/core/hardware/hardware_detector.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_safe_area.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/device_profile_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
part 'onboarding_category_filters_dialog.dart';
part 'onboarding_subscription_dialog.dart';
part 'onboarding_screen_widgets.dart';

final deviceHardwareDetectionProvider =
    Provider<Future<HardwareSpecs> Function()>(
  (ref) => HardwareDetectorService.analyze,
);

/// Sprint Phase 1 — Configuration du premier lancement.
///
/// Diagnostique l'appareil (matériel, connexion, mémoire), recommande un
/// profil Eco/Standard/Ultra et applique les réglages de lecture associés.
/// L'utilisateur peut valider la recommandation ou l'ajuster manuellement,
/// navigation télécommande (d-pad).
class OnboardingConfigScreen extends ConsumerStatefulWidget {
  const OnboardingConfigScreen({super.key});

  @override
  ConsumerState<OnboardingConfigScreen> createState() =>
      _OnboardingConfigScreenState();
}

class _OnboardingConfigScreenState
    extends ConsumerState<OnboardingConfigScreen> {
  late Future<HardwareSpecs> _detection;
  HardwareSpecs? _specs;
  DeviceProfile? _selected;

  /// Moteur choisi explicitement ; sinon il suit le profil affiché.
  RenderEngine? _selectedEngine;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _detection = ref.read(deviceHardwareDetectionProvider)();
  }

  RenderEngine _engineFor(DeviceProfile profile) =>
      _selectedEngine ?? RenderEngine.forProfile(profile);

  Future<void> _validate() async {
    final profile = _selected ?? _specs?.recommendedProfile;
    if (profile == null || _saving) return;
    setState(() => _saving = true);
    final storage = ref.read(storageServiceProvider);
    final engine = _engineFor(profile);
    await storage.setSetting(kDeviceProfileKey, profile.name);
    await storage.setSetting(kRenderEngineKey, engine.name);
    await HardwareDetectorService.setRenderEngine(engine);
    await storage.setSetting(kOnboardingDoneKey, true);
    if (!mounted) return;
    ref.invalidate(deviceProfileProvider);
    ref.invalidate(renderEngineProvider);
    context.go('/startup');
  }

  String _profileDescription(DeviceProfile profile) {
    final l = AppLocalizations.of(context);
    return switch (profile) {
      DeviceProfile.eco => l.onboardingEcoDescription,
      DeviceProfile.standard => l.onboardingStandardDescription,
      DeviceProfile.ultra => l.onboardingUltraDescription,
    };
  }

  IconData _profileIcon(DeviceProfile profile) {
    return switch (profile) {
      DeviceProfile.eco => Icons.battery_saver_rounded,
      DeviceProfile.standard => Icons.speed_rounded,
      DeviceProfile.ultra => Icons.rocket_launch_rounded,
    };
  }

  Widget _buildHeader() {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.onboardingWelcome,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l.onboardingSubtitle,
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceCard(HardwareSpecs specs) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final memory = specs.totalRamMb <= 0
        ? l.onboardingUnknownMemory
        : specs.totalRamMb >= 1024
            ? l.onboardingMemoryGb(
                NumberFormat.decimalPatternDigits(
                  locale: l.localeName,
                  decimalDigits: 1,
                ).format(specs.totalRamMb / 1024),
              )
            : l.onboardingMemoryMb(specs.totalRamMb.toString());
    final connection = switch (specs.connection) {
      ConnectionKind.ethernet => 'Ethernet',
      ConnectionKind.wifi => 'Wi-Fi',
      ConnectionKind.mobile => l.onboardingMobileNetwork,
      ConnectionKind.other => l.onboardingOtherNetwork,
      ConnectionKind.none => l.offline,
    };
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.onboardingDeviceDetected,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 14),
          _DeviceRow(
            icon: Icons.tv_outlined,
            label: l.onboardingDevice,
            value: specs.isTv ? '${specs.deviceName} (TV)' : specs.deviceName,
          ),
          _DeviceRow(
            icon: Icons.memory_rounded,
            label: l.memory,
            value: memory,
          ),
          _DeviceRow(
            icon: Icons.wifi_rounded,
            label: l.onboardingConnection,
            value: connection,
          ),
          _DeviceRow(
            icon: Icons.straighten_rounded,
            label: l.sdkAndroid,
            value: specs.sdkInt > 0 ? 'API ${specs.sdkInt}' : '—',
          ),
          if (specs.activeRenderer != null)
            _DeviceRow(
              icon: Icons.layers_outlined,
              label: l.onboardingActiveRenderer,
              value: specs.activeRenderer!.label,
            ),
        ],
      ),
    );
  }

  /// Choix du moteur de rendu : celui du profil affiché est recommandé et
  /// présélectionné ; un choix explicite l'emporte ensuite sur le profil.
  Widget _buildRendererCard(HardwareSpecs specs, DeviceProfile profile) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final chosen = _engineFor(profile);
    final recommended = RenderEngine.forProfile(profile);

    Widget option(RenderEngine engine) {
      final isSelected = chosen == engine;
      final description = switch (engine) {
        RenderEngine.skia => l.onboardingRendererSkiaDescription,
        RenderEngine.impeller => l.onboardingRendererImpellerDescription,
      };
      return _FocusableOption(
        key: ValueKey('render-engine-${engine.name}'),
        onTap: _saving ? null : () => setState(() => _selectedEngine = engine),
        selected: isSelected,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: engine == recommended
                ? scheme.primaryContainer
                : scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? scheme.primary : scheme.outlineVariant,
              width: isSelected ? 2.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      engine.label,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              if (isSelected) Icon(Icons.check_circle, color: scheme.primary),
            ],
          ),
        ),
      );
    }

    final other = RenderEngine.values.firstWhere((e) => e != recommended);
    return Container(
      key: const ValueKey('render-engine-options'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.onboardingChooseRenderer,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 10),
          option(recommended),
          const SizedBox(height: 8),
          option(other),
          if (specs.activeRenderer != null &&
              specs.activeRenderer != chosen) ...[
            const SizedBox(height: 8),
            Text(
              l.onboardingRendererRestart,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProfileCard(DeviceProfile profile, {bool highlight = true}) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final profileName =
        profile == DeviceProfile.eco ? l.onboardingEco : profile.label;
    final isSelected = (_selected ?? _specs?.recommendedProfile) == profile;
    return _FocusableOption(
      onTap: _saving ? null : () => setState(() => _selected = profile),
      selected: isSelected,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: highlight
                ? [scheme.primaryContainer, scheme.surfaceContainerLow]
                : [scheme.surfaceContainerHigh, scheme.surfaceContainerHigh],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? scheme.primary : scheme.outlineVariant,
            width: isSelected ? 2.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child:
                  Icon(_profileIcon(profile), size: 22, color: scheme.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.onboardingProfile(profileName),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _profileDescription(profile),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            if (isSelected) Icon(Icons.check_circle, color: scheme.primary),
          ],
        ),
      ),
    );
  }

  Widget _buildActions() {
    final l = AppLocalizations.of(context);
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: TvFocus(
        autofocus: true,
        onActivate: _saving ? null : _validate,
        child: FilledButton.icon(
          onPressed: _saving ? null : _validate,
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Icon(Icons.check_circle_outline),
          label: Text(l.confirmAndContinue),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      body: TvSafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(),
            Expanded(
              child: FutureBuilder<HardwareSpecs>(
                future: _detection,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 16),
                          Text(l.multiAnalyzingDevice),
                        ],
                      ),
                    );
                  }
                  final specs = snapshot.data;
                  if (specs == null) {
                    final l = AppLocalizations.of(context);
                    return Center(child: Text(l.diagnosticUnavailable));
                  }
                  _specs ??= specs;
                  final recommended = specs.recommendedProfile;
                  final displayed = _selected ?? recommended;
                  final deviceColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildDeviceCard(specs),
                      const SizedBox(height: 16),
                      _buildRendererCard(specs, displayed),
                    ],
                  );
                  final profileOptions = Column(
                    key: const ValueKey('device-profile-options'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l.onboardingChooseProfile,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                      ),
                      const SizedBox(height: 10),
                      _buildProfileCard(recommended, highlight: true),
                      for (final profile in DeviceProfile.values)
                        if (profile != recommended) ...[
                          const SizedBox(height: 10),
                          _buildProfileCard(profile, highlight: false),
                        ],
                      if (displayed.disable3D) ...[
                        const SizedBox(height: 10),
                        _buildProfileHint(displayed),
                      ],
                    ],
                  );
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final sideBySide = constraints.maxWidth >= 600;
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                        child: sideBySide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: deviceColumn),
                                  const SizedBox(width: 16),
                                  Expanded(child: profileOptions),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  deviceColumn,
                                  const SizedBox(height: 16),
                                  profileOptions,
                                ],
                              ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: _buildActions(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileHint(DeviceProfile profile) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      profile.disable3D ? AppLocalizations.of(context).onboardingEcoHint : '',
      style: Theme.of(context)
          .textTheme
          .bodySmall
          ?.copyWith(color: scheme.onSurfaceVariant),
    );
  }
}
