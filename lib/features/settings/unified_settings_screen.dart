import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:orbit_3d_flutter/core/utils/hive_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_safe_area.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/features/player/widgets/audio_controls_sheet.dart';
import 'package:orbit_3d_flutter/features/settings/advanced_settings_screen.dart';
import 'package:orbit_3d_flutter/features/settings/category_filter_screen.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/settings_widgets.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/player_engine_config_sheet.dart'
    show showPlayerEngineConfigSheet;
import 'package:orbit_3d_flutter/features/settings/widgets/memory_settings_panel.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/readme_contact_dialog.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/update_dialog.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/providers/preferences_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';
import 'package:orbit_3d_flutter/providers/tv_mode_provider.dart';
import 'package:orbit_3d_flutter/features/settings/cloud_account_screen.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/encrypted_activity_sync_provider.dart';
import 'package:orbit_3d_flutter/services/settings_backup_service.dart';

part 'unified_settings_dialogs.dart';
part 'unified_settings_sections.dart';

/// Configuration unifiée (style XCIPTV) — fusionne SettingsScreen + AdvancedSettingsScreen.
/// Organisé en sections logiques avec icônes explicites, navigation au D-pad/TV.
class UnifiedSettingsScreen extends ConsumerStatefulWidget {
  const UnifiedSettingsScreen({super.key});

  @override
  ConsumerState<UnifiedSettingsScreen> createState() =>
      _UnifiedSettingsScreenState();
}

class _UnifiedSettingsScreenState extends ConsumerState<UnifiedSettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final tvMode = ref.watch(tvModeProvider);
    final fitTv = (ref.watch(realTvProvider) || tvMode) &&
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final groups = [
      ..._AccountSection.groups(context),
      ..._AdvancedSection.groups(context, ref),
      _AdvancedSection.applicationGroup(context),
      _AdvancedSection.sensitiveGroup(context, ref),
    ];
    // TV : trois rangées sans défilement ; les deux derniers groupes se partagent
    // la dernière.
    final rows = [
      for (final group in groups.take(groups.length - 2)) [group],
      groups.sublist(groups.length - 2),
    ];
    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: AppLocalizations.of(context).backTooltip,
                onPressed: () => context.pop(),
              )
            : null,
        title: Text(AppLocalizations.of(context).settingsTitle),
      ),
      body: TvSafeArea(
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(
            requestFocusCallback: (
              node, {
              alignment,
              alignmentPolicy,
              duration,
              curve,
            }) {
              node.requestFocus();
              final focusContext = node.context;
              if (focusContext != null) {
                Scrollable.ensureVisible(
                  focusContext,
                  alignmentPolicy:
                      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                );
                Scrollable.ensureVisible(
                  focusContext,
                  alignmentPolicy:
                      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
                );
              }
            },
          ),
          child: LayoutBuilder(
            builder: (context, viewport) {
              final sizing = fitTv
                  ? _SettingsSizing.forViewport(context, viewport, rows)
                  : null;
              return _SettingsSizingScope(
                sizing: sizing,
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(fitTv ? 8 : 12),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final gap = fitTv ? _SettingsSizing.gap : 6.0;
                      final minColumns = constraints.maxWidth >= 312 ? 4 : 1;
                      final columns = ((constraints.maxWidth + gap) / 108)
                          .floor()
                          .clamp(minColumns, 6);
                      final cellWidth =
                          (constraints.maxWidth - gap * (columns - 1)) /
                              columns;
                      return ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: fitTv
                              ? (viewport.maxHeight - 16)
                                  .clamp(0.0, double.infinity)
                              : 0,
                        ),
                        child: Column(
                          mainAxisAlignment: fitTv
                              ? MainAxisAlignment.spaceBetween
                              : MainAxisAlignment.start,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (fitTv)
                              for (final row in rows)
                                _SettingsGroupRow(groups: row)
                            else
                              Wrap(
                                spacing: gap,
                                runSpacing: gap,
                                children: [
                                  for (final group in groups)
                                    SizedBox(
                                      width: cellWidth *
                                              group.children.length
                                                  .clamp(1, columns) +
                                          gap *
                                              (group.children.length
                                                      .clamp(1, columns) -
                                                  1),
                                      child: group,
                                    ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
