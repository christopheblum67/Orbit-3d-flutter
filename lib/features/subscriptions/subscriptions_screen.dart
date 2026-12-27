import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/core/constants/app_constants.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_logo_icon.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus_ring.dart';
import 'package:orbit_3d_flutter/features/startup/refresh_progress_screen.dart';
import 'package:orbit_3d_flutter/features/subscriptions/widgets/connection_error_dialog.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/subscription_provider.dart';
import 'package:orbit_3d_flutter/services/xtream_url_builder.dart';

part 'subscriptions_dialogs.dart';
part 'subscriptions_widgets.dart';

bool _sameSubscriptionSource(Subscription a, Subscription b) {
  if (a.id == b.id || a.type != b.type) return false;
  final aUrl = a.type == SubscriptionType.xtream
      ? XtreamUrlBuilder.trimBaseUrl(a.baseUrl ?? '')
      : (a.m3uUrl ?? '').trim();
  final bUrl = b.type == SubscriptionType.xtream
      ? XtreamUrlBuilder.trimBaseUrl(b.baseUrl ?? '')
      : (b.m3uUrl ?? '').trim();
  final uri = Uri.tryParse(aUrl);
  if (aUrl != bUrl ||
      uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty) {
    return false;
  }
  if (a.type == SubscriptionType.m3u) return true;
  return a.username != null &&
      a.username!.trim().isNotEmpty &&
      a.password != null &&
      a.password!.isNotEmpty &&
      a.username == b.username &&
      a.password == b.password;
}

class SubscriptionsScreen extends ConsumerStatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  ConsumerState<SubscriptionsScreen> createState() =>
      _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends ConsumerState<SubscriptionsScreen> {
  bool _refreshing = false;
  bool _activating = false;
  bool _autofocusPending = true;
  static const _restartChannel = MethodChannel('orbit/restart');

  Future<void> _forceRefresh() async {
    if (_refreshing || ref.read(activeSubscriptionProvider) == null) return;
    setState(() => _refreshing = true);
    try {
      final result = await showRefreshProgress(context);
      if (!mounted || result == null) return;
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            result ? l.subscriptionRefreshSuccess : l.subscriptionRefreshFailed,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final subs = ref.watch(subscriptionsProvider);
    final activeId = ref.watch(activeSubscriptionProvider)?.id;
    final duplicateIds = <String>{
      for (final sub in subs)
        if (subs.any((other) => _sameSubscriptionSource(sub, other))) sub.id,
    };
    final connectionError =
        GoRouterState.of(context).uri.queryParameters['connectionError'] == '1';

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? TvFocusRing(
                circular: true,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: l.profileBack,
                  onPressed: () => context.pop(),
                ),
              )
            : null,
        title: Text(l.subscriptionTitle),
        actions: [
          TvFocusRing(
            circular: true,
            child: IconButton(
              tooltip: l.addSubscription,
              icon: const Icon(Icons.add_rounded),
              onPressed: () => _showAddSubscriptionDialog(context),
            ),
          ),
        ],
      ),
      body: subs.isEmpty
          ? _EmptyState(
              onAdd: () => _showAddSubscriptionDialog(context),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (connectionError) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        l.subscriptionConnectionHelp,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const _CategoryFilterInfoBanner(),
                const SizedBox(height: 12),
                if (duplicateIds.isNotEmpty) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          const Icon(Icons.content_copy_rounded),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(l.subscriptionDuplicateHelp),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Align(
                  alignment: Alignment.center,
                  child: OutlinedButton.icon(
                    onPressed:
                        activeId == null || _refreshing ? null : _forceRefresh,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      l.subscriptionRefreshActive,
                      textAlign: TextAlign.center,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          Theme.of(context).colorScheme.onSurfaceVariant,
                      side: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (activeId == null)
                  _NoActiveBanner(
                    onAdd: () => _showAddSubscriptionDialog(context),
                  ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final circleDiameter = (constraints.maxWidth * 0.2)
                        .clamp(200.0, 250.0)
                        .toDouble();
                    return SizedBox(
                      height: circleDiameter + 44,
                      child: _buildSubCards(
                        context,
                        ref,
                        subs,
                        activeId,
                        duplicateIds,
                        circleDiameter,
                      ),
                    );
                  },
                ),
              ],
            ),
    );
  }

  Widget _buildSubCards(
    BuildContext context,
    WidgetRef ref,
    List<Subscription> subs,
    String? activeId,
    Set<String> duplicateIds,
    double circleDiameter,
  ) {
    final cardWidth = circleDiameter + 84;
    // Focus initial du D-pad : une seule fois, et seulement si la page est au
    // premier plan. Sinon une carte créée derrière un dialogue (ajout d'un
    // abonnement) lui volait le focus.
    final autofocusAllowed =
        _autofocusPending && (ModalRoute.of(context)?.isCurrent ?? true);
    if (autofocusAllowed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _autofocusPending = false;
      });
    }
    return ListView.separated(
      key: const PageStorageKey<String>('subscriptions-carousel'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      itemCount: subs.length,
      separatorBuilder: (_, __) => const SizedBox(width: 16),
      itemBuilder: (context, index) {
        final sub = subs[index];
        final isActive = sub.id == activeId;
        return SizedBox(
          width: cardWidth,
          child: _SubscriptionCard(
            subscription: sub,
            isActive: isActive,
            autofocus: autofocusAllowed &&
                (activeId == null ? index == 0 : isActive),
            isPossibleDuplicate: duplicateIds.contains(sub.id),
            circleDiameter: circleDiameter,
            onTap: () async {
              if (!isActive) {
                await _activateSubscription(sub);
              }
            },
            onTest: () =>
                ref.read(subscriptionsProvider.notifier).testConnection(sub),
            onEdit: () => _showEditSubscriptionDialog(context, ref, sub),
            onDelete: () => _confirmDelete(context, ref, sub),
          ),
        );
      },
    );
  }

  Future<void> _activateSubscription(
    Subscription sub, {
    bool restartAfterActivation = false,
  }) async {
    if (_activating) return;
    _activating = true;
    try {
      final notifier = ref.read(subscriptionsProvider.notifier);
      await notifier.setActive(sub.id);
      if (restartAfterActivation &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        if (!ref
            .read(subscriptionsProvider)
            .any((s) => s.id == sub.id && s.isActive)) {
          throw StateError('Abonnement actif introuvable');
        }
        try {
          await notifier.prepareActiveSubscriptionRestart(sub.id);
          if (!mounted) return;
          final restarted =
              await _restartChannel.invokeMethod<bool>('restartApp');
          if (restarted != true) throw StateError('Redémarrage refusé');
        } catch (e, st) {
          LoggerService.instance.error(
            'SubscriptionsScreen.restart failed',
            error: e,
            stackTrace: st,
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                    AppLocalizations.of(context).subscriptionRestartFailed,),
              ),
            );
          }
        }
      } else if (mounted) {
        context.go('/startup');
      }
    } catch (e, st) {
      LoggerService.instance.error(
        'SubscriptionsScreen.activateSubscription failed',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(AppLocalizations.of(context).subscriptionActivationFailed),
          ),
        );
      }
    } finally {
      _activating = false;
    }
  }

  Future<void> _showAddSubscriptionDialog(BuildContext context) async {
    final added = await showDialog<Subscription>(
      context: context,
      builder: (_) => const _SubscriptionFormDialog(),
    );
    if (!context.mounted || added == null) return;
    final activate = await showDialog<bool>(
      context: context,
      builder: (_) => _AddedSubscriptionDialog(subscription: added),
    );
    if (activate == true && mounted) {
      await _activateSubscription(added, restartAfterActivation: true);
    }
  }

  void _showEditSubscriptionDialog(
    BuildContext context,
    WidgetRef ref,
    Subscription sub,
  ) {
    showDialog(
      context: context,
      builder: (_) => _SubscriptionFormDialog(
        subscription: sub,
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Subscription sub,
  ) async {
    final cancelFocus = FocusNode();
    final confirmFocus = FocusNode();

    void requestFocus(FocusNode focus) {
      if (mounted) {
        focus.requestFocus();
      }
    }

    final notifier = ref.read(subscriptionsProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    var deleting = false;
    Future<void> confirm(BuildContext dialogContext) async {
      if (deleting) return;
      deleting = true;
      Navigator.pop(dialogContext);
      try {
        await notifier.deleteSubscription(sub.id);
      } catch (error) {
        messenger.showSnackBar(SnackBar(content: Text(userFriendlyError(error))));
      }
    }

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(ctx).subscriptionDeleteTitle),
        content:
            Text(AppLocalizations.of(ctx).subscriptionDeleteHelp(sub.name)),
        actions: [
          TvFocus(
            focusNode: cancelFocus,
            onActivate: () => Navigator.pop(ctx),
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
                requestFocus(confirmFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: ExcludeFocus(
              child: FilledButton.tonal(
                onPressed: () => Navigator.pop(ctx),
                child: Text(AppLocalizations.of(ctx).cancel),
              ),
            ),
          ),
          TvFocus(
            focusNode: confirmFocus,
            autofocus: true,
            onActivate: () => confirm(ctx),
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
                requestFocus(cancelFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: ExcludeFocus(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                ),
                onPressed: () => confirm(ctx),
                child: Text(AppLocalizations.of(ctx).profileDelete),
              ),
            ),
          ),
        ],
      ),
    );
    cancelFocus.dispose();
    confirmFocus.dispose();
  }
}
