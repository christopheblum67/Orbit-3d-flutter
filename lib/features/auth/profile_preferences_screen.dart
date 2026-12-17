import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_scope.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_choice_dialog.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_list_row.dart';
import 'package:orbit_3d_flutter/providers/preferences_provider.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/advanced_settings_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/profile_pin_guard.dart';

class ProfilePreferencesScreen extends ConsumerStatefulWidget {
  const ProfilePreferencesScreen({super.key});

  @override
  ConsumerState<ProfilePreferencesScreen> createState() =>
      _ProfilePreferencesScreenState();
}

class _ProfilePreferencesScreenState
    extends ConsumerState<ProfilePreferencesScreen> {
  static const _languageCodes = ['fr', 'en', 'es', 'de', 'it', 'ar'];

  bool _removingProfilePins = false;

  Future<void> _removeProfilePins() async {
    if (_removingProfilePins) return;
    final l = AppLocalizations.of(context);
    setState(() => _removingProfilePins = true);
    try {
      final storage = ref.read(storageServiceProvider);
      final profiles = await storage.getProfiles();
      if (!mounted) return;
      final count = profiles.where((profile) => profile.hasPin).length;
      if (count == 0) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.profilePinsNone)));
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => DpadScope(
          child: AlertDialog(
            title: Text(l.profilePinsRemoveQuestion),
            content: Text(l.profilePinsRemoveConfirmation(count)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l.cancel),
              ),
              FilledButton(
                autofocus: true,
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  foregroundColor: Theme.of(dialogContext).colorScheme.onError,
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(l.profilePinsRemove),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true || !mounted) return;
      final clearedProfiles =
          await ref.read(profilePinGuardProvider).withUnlockedProfiles(
                () async => (await storage.getProfiles())
                    .map((profile) => profile.id),
                storage.clearProfilePins,
              );
      if (!mounted) return;
      final current = ref.read(currentProfileProvider);
      if (current != null &&
          clearedProfiles.any((profile) => profile.id == current.id)) {
        ref.read(currentProfileProvider.notifier).setUserProfile(
              current.copyWith(clearPin: true, updatedAt: DateTime.now()),
            );
      }
      ref.invalidate(profilesProvider);
      for (final profile in clearedProfiles) {
        await ref.read(profilePinGuardProvider).clear(profile.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(clearedProfiles.isEmpty
            ? l.profilePinsNothingToRemove
            : l.profilePinsRemoved(clearedProfiles.length),),
      ),);
    } on ProfilePinLockedException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.profilePinsLocked)));
      }
    } catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(
        exception: error,
        stack: stack,
        context: ErrorDescription('suppression des codes PIN des profils'),
      ),);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.profilePinsRemoveFailed)));
      }
    } finally {
      if (mounted) setState(() => _removingProfilePins = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final notifier = ref.read(preferencesProvider.notifier);
    final profile = ref.watch(currentProfileProvider);

    Future<void> setMultiTv(bool enabled) async {
      try {
        await ref
            .read(currentProfileProvider.notifier)
            .setMultiTvEnabled(enabled);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l.preferenceMultiTvFailed),
            ),
          );
        }
      }
    }

    Future<void> setQuickStart(bool enabled) async {
      try {
        await ref
            .read(currentProfileProvider.notifier)
            .setQuickStartEnabled(enabled);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l.preferenceMultiTvFailed)),
          );
        }
      }
    }

    final livePreview =
        ref.watch(advancedSettingsProvider).livePreviewVideo ?? true;

    Future<void> chooseTheme() async {
      final value = await showTvChoiceDialog<String>(
        context: context,
        title: l.theme,
        selected: prefs.theme,
        choices: [
          TvChoice('system', l.system),
          TvChoice('light', l.preferenceLight),
          TvChoice('dark', l.preferenceDark),
        ],
      );
      if (value != null) notifier.setTheme(value);
    }

    Future<void> chooseLanguage() async {
      final value = await showTvChoiceDialog<String>(
        context: context,
        title: l.language,
        selected: prefs.language,
        choices: [
          for (final code in _languageCodes)
            TvChoice(code, _langLabel(code)),
        ],
      );
      if (value != null) notifier.setLanguage(value);
    }

    return Scaffold(
      appBar: AppBar(
        // Retour toujours visible : en route racine (accès direct par les
        // réglages), `canPop()` est false et l'icône disparaissait.
        leading: TvFocus(
          onActivate: () {
            final router = GoRouter.of(context);
            if (router.canPop()) {
              router.pop();
            } else {
              router.go('/settings');
            }
          },
          child: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go('/settings');
              }
            },
          ),
        ),
        title: Text(l.preferences),
      ),
      body: ListView(
        children: [
          TvListRow(
            autofocus: true,
            onActivate: chooseTheme,
            child: ListTile(
              leading: const Icon(Icons.settings_brightness_outlined),
              title: Text(l.theme),
              subtitle: Text(_themeLabel(prefs.theme, l)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: chooseTheme,
            ),
          ),
          TvListRow(
            onActivate: chooseLanguage,
            child: ListTile(
              leading: const Icon(Icons.language_outlined),
              title: Text(l.language),
              subtitle: Text(_langLabel(prefs.language)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: chooseLanguage,
            ),
          ),
          TvListRow(
            enabled: profile != null,
            onActivate: profile == null
                ? null
                : () => setMultiTv(!profile.multiTvEnabled),
            child: SwitchListTile(
              secondary: const Icon(Icons.grid_view_rounded),
              title: Text(l.multiTvTitle),
              subtitle: Text(l.preferenceMultiTvHelp),
              value: profile?.multiTvEnabled ?? true,
              onChanged: profile == null ? null : setMultiTv,
            ),
          ),
          TvListRow(
            enabled: profile != null,
            onActivate: profile == null
                ? null
                : () => setQuickStart(!profile.quickStartEnabled),
            child: SwitchListTile(
              secondary: const Icon(Icons.bolt_outlined),
              title: Text(l.preferenceQuickStart),
              subtitle: Text(l.preferenceQuickStartHelp),
              value: profile?.quickStartEnabled ?? false,
              onChanged: profile == null ? null : setQuickStart,
            ),
          ),
          TvListRow(
            onActivate: () => notifier.setAllowRecording(!prefs.allowRecording),
            child: SwitchListTile(
              secondary: const Icon(Icons.video_camera_back_outlined),
              title: Text(l.preferenceAllowRecording),
              subtitle: Text(l.preferenceRecordingHelp),
              value: prefs.allowRecording,
              onChanged: (v) => notifier.setAllowRecording(v),
            ),
          ),
          TvListRow(
            onActivate: () => ref
                .read(advancedSettingsProvider.notifier)
                .setLivePreviewVideo(!livePreview),
            child: SwitchListTile(
              secondary: const Icon(Icons.live_tv_outlined),
              title: Text(l.preferenceLivePreview),
              subtitle: Text(l.preferenceLivePreviewHelp),
              value: livePreview,
              onChanged: ref
                  .read(advancedSettingsProvider.notifier)
                  .setLivePreviewVideo,
            ),
          ),
          TvListRow(
            enabled: !_removingProfilePins,
            onActivate: _removeProfilePins,
            child: ListTile(
              leading: const Icon(Icons.lock_open_rounded),
              title: Text(l.profilePinsRemoveAll),
              subtitle: Text(l.profilePinsRemoveHelp),
              enabled: !_removingProfilePins,
              onTap: _removingProfilePins ? null : _removeProfilePins,
            ),
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                l.preferenceProfileHelp,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  String _themeLabel(String theme, AppLocalizations l) {
    switch (theme) {
      case 'light':
        return l.preferenceLight;
      case 'dark':
        return l.preferenceDark;
      default:
        return l.system;
    }
  }

  String _langLabel(String lang) {
    switch (lang) {
      case 'en':
        return 'English';
      case 'es':
        return 'Español';
      case 'de':
        return 'Deutsch';
      case 'it':
        return 'Italiano';
      case 'ar':
        return 'العربية';
      default:
        return 'Français';
    }
  }
}
