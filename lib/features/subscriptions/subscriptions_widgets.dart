part of 'subscriptions_screen.dart';

class _NoActiveBanner extends StatelessWidget {
  final VoidCallback onAdd;

  const _NoActiveBanner({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        // Fonds pleins : un fond translucide s'effaçait sur le noir de la page.
        color: Color.alphaBlend(
          scheme.secondaryContainer.withValues(alpha: 0.35),
          scheme.surfaceContainerHigh,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.secondary.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: scheme.secondary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l.subscriptionNoActive,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ),
          TextButton.icon(
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(l.subscriptionActivate),
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onAdd;

  const _EmptyState({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const OrbitLogoIcon(size: 100),
            const SizedBox(height: 20),
            Text(
              l.subscriptionNone,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              l.subscriptionEmptyHelp,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 24),
            TvFocus(
              onActivate: onAdd,
              child: FilledButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: Text(l.addSubscription),
                onPressed: onAdd,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryFilterInfoBanner extends StatelessWidget {
  const _CategoryFilterInfoBanner();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          scheme.secondaryContainer.withValues(alpha: 0.45),
          scheme.surfaceContainerHigh,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.secondary.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: scheme.secondary, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l.subscriptionFilterHelp,
            ),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionCard extends ConsumerWidget {
  final Subscription subscription;
  final bool isActive;
  final bool isPossibleDuplicate;
  final double circleDiameter;
  final VoidCallback onTap;
  final Future<void> Function() onTest;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// Focus initial du D-pad : l'abonnement actif (ou le premier à défaut).
  final bool autofocus;

  const _SubscriptionCard({
    required this.subscription,
    required this.isActive,
    required this.isPossibleDuplicate,
    required this.circleDiameter,
    required this.onTap,
    required this.onTest,
    required this.onEdit,
    required this.onDelete,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isTesting = ref.watch(subscriptionsTestingProvider).contains(
          subscription.id,
        );
    final isXtream = subscription.type == SubscriptionType.xtream;
    final circlePadding = (circleDiameter * 0.09).clamp(12.0, 22.0).toDouble();
    final iconSize = (circleDiameter * 0.12).clamp(22.0, 30.0).toDouble();
    final status = subscription.lastTestResult;
    final ok = status == TestResultStatus.success;
    final resultColor = ok ? Colors.green : scheme.error;
    final latency = subscription.lastTestLatencyMs;
    final resultText = isTesting
        ? l.subscriptionTesting
        : status == TestResultStatus.untested
            ? l.subscriptionUntested
            : ok
                ? (latency == null
                    ? l.subscriptionTestOk
                    : l.subscriptionTestLatency(latency))
                : l.subscriptionTestFailed;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppConstants.radiusLg),
        // Fond plein : la carte doit se lire sur l'écran (un fond translucide
        // s'effaçait sur le noir de la page).
        color: scheme.surfaceContainerHigh,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TvFocus(
            autofocus: autofocus,
            circular: true,
            glow: false,
            focusScale: 1.03,
            onActivate: onTap,
            child: GestureDetector(
              onTap: onTap,
              child: Semantics(
                button: true,
                label: '${l.subscriptionSemantic(subscription.name)}'
                    '${isActive ? ', ${l.subscriptionSemanticActive}' : ''}'
                    '${isPossibleDuplicate ? ', ${l.subscriptionSemanticDuplicate}' : ''}',
                child: Container(
                  key: ValueKey<String>(
                      'subscription-circle-${subscription.id}',),
                  width: circleDiameter,
                  height: circleDiameter,
                  padding: EdgeInsets.all(circlePadding),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isActive
                        ? Color.alphaBlend(
                            scheme.primaryContainer.withValues(alpha: 0.55),
                            scheme.surfaceContainerHighest,
                          )
                        : scheme.surfaceContainerHighest,
                    border: Border.all(
                      color: isActive
                          ? scheme.primary
                          : scheme.outlineVariant.withValues(alpha: 0.6),
                      width: isActive ? 3 : 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (isActive ? scheme.primary : Colors.black)
                            .withValues(alpha: isActive ? 0.4 : 0.25),
                        blurRadius: isActive ? 22 : 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isXtream ? Icons.dns_rounded : Icons.playlist_play,
                        size: iconSize,
                        color: scheme.primary,
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isXtream ? 'XTREAM' : 'M3U',
                            style: textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (isPossibleDuplicate) ...[
                            const SizedBox(width: 6),
                            Tooltip(
                              message: l.subscriptionPossibleDuplicate,
                              child: const Icon(Icons.content_copy_rounded,
                                  size: 18,),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subscription.name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _host(l, subscription),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (isActive)
                        const _ActiveBadge()
                      else
                        Text(
                          l.subscriptionInactive,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isTesting)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else if (status != TestResultStatus.untested)
                            Icon(
                              ok ? Icons.check_circle : Icons.error,
                              size: 16,
                              color: resultColor,
                            ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              resultText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: status == TestResultStatus.untested ||
                                        isTesting
                                    ? scheme.onSurfaceVariant
                                    : resultColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TvFocus(
                circular: true,
                glow: false,
                onActivate:
                    isTesting ? null : () => _testWithErrorDialog(context, ref),
                child: ExcludeFocus(
                  child: IconButton.filledTonal(
                    tooltip: l.subscriptionTestAction,
                    icon: const Icon(Icons.wifi_find),
                    onPressed: isTesting
                        ? null
                        : () => _testWithErrorDialog(context, ref),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              TvFocus(
                circular: true,
                glow: false,
                onActivate: onEdit,
                child: ExcludeFocus(
                  child: IconButton.filledTonal(
                    tooltip: l.profileEdit,
                    icon: const Icon(Icons.edit),
                    onPressed: onEdit,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              TvFocus(
                circular: true,
                glow: false,
                onActivate: onDelete,
                child: ExcludeFocus(
                  child: IconButton.filledTonal(
                    tooltip: l.profileDelete,
                    icon: const Icon(Icons.delete),
                    onPressed: onDelete,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Seul l'hôte est affiché : une URL M3U ou Xtream peut contenir des
  /// identifiants.
  String _host(AppLocalizations l, Subscription sub) {
    final raw = sub.type == SubscriptionType.xtream ? sub.baseUrl : sub.m3uUrl;
    if (raw == null || raw.isEmpty) return l.subscriptionIncomplete;
    final host = Uri.tryParse(raw)?.host ?? '';
    return host.isEmpty ? l.subscriptionIncomplete : host;
  }

  Future<void> _testWithErrorDialog(BuildContext context, WidgetRef ref) async {
    await onTest();
    if (!context.mounted) return;

    final matches = ref
        .read(subscriptionsProvider)
        .where((item) => item.id == subscription.id);
    final updatedSubscription = matches.isEmpty ? null : matches.first;
    final error = updatedSubscription?.lastTestError;
    if (updatedSubscription?.lastTestResult != TestResultStatus.error ||
        error == null ||
        error.isEmpty) {
      return;
    }

    await showConnectionErrorDialog(
      context,
      error,
      type: subscription.type,
      onRetry: () => _testWithErrorDialog(context, ref),
    );
  }
}

class _ActiveBadge extends StatelessWidget {
  const _ActiveBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(AppConstants.radiusSm),
      ),
      child: Text(
        AppLocalizations.of(context).profileActive.toUpperCase(),
        style: TextStyle(
          color: scheme.onPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
