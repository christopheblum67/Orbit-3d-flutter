import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/categories_rail.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_safe_area.dart';
import 'package:orbit_3d_flutter/features/premium/premium_sections.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/providers/premium_provider.dart';

/// Orbit Premium : essai gratuit de 14 jours, paiement et codes promo.
///
/// Simulation locale (voir [PremiumNotifier]) : rien n'est facturé et aucune
/// fonctionnalité n'est verrouillée. Les sections se choisissent dans le même
/// rail de catégories que Films et Séries (navigation D-pad identique).
class PremiumScreen extends ConsumerStatefulWidget {
  const PremiumScreen({super.key, this.initialSection = 'overview'});

  final String initialSection;

  @override
  ConsumerState<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends ConsumerState<PremiumScreen> {
  late String _section = widget.initialSection;

  @override
  void initState() {
    super.initState();
    // Relit l'état enregistré (le notifier démarre vide).
    unawaited(Future.microtask(() => ref.read(premiumProvider.notifier).load()));
  }

  Widget _content() {
    return switch (_section) {
      'trial' => const PremiumTrialSection(),
      'payment' => const PremiumPaymentSection(),
      'promo' => const PremiumPromoSection(),
      _ => PremiumOverviewSection(
          onNeedPayment: () => setState(() => _section = 'payment'),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final loaded = ref.watch(premiumProvider.select((s) => s.loaded));
    final categories = [
      MediaCategory(id: 'overview', name: l.premiumSectionOverview),
      MediaCategory(id: 'trial', name: l.premiumSectionTrial),
      MediaCategory(id: 'payment', name: l.premiumSectionPayment),
      MediaCategory(id: 'promo', name: l.premiumSectionPromo),
    ];
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: l.backTooltip,
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
        title: Text(l.premiumTitle),
      ),
      body: TvSafeArea(
        minimum: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: scheme.tertiaryContainer.withValues(alpha: 0.5),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(
                l.premiumSimulationNote,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onTertiaryContainer,
                    ),
              ),
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CategoriesRail(
                    categories: categories,
                    selectedId: _section,
                    focusSelectedOnMount: ref.read(tvModeNotifierProvider).enabled,
                    onSelected: (id) => setState(() => _section = id),
                  ),
                  Expanded(
                    child: loaded
                        ? SingleChildScrollView(
                            padding: const EdgeInsets.all(18),
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 760),
                                child: _content(),
                              ),
                            ),
                          )
                        : const Center(child: CircularProgressIndicator()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
