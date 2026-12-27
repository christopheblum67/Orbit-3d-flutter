import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_form_field.dart';
import 'package:orbit_3d_flutter/features/premium/premium_card.dart';
import 'package:orbit_3d_flutter/features/premium/premium_models.dart';
import 'package:orbit_3d_flutter/features/premium/premium_promos.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/premium_provider.dart';

String _date(BuildContext context, DateTime date) =>
    DateFormat.yMMMMd(Localizations.localeOf(context).toString()).format(date);

String _price(BuildContext context, int cents) => NumberFormat.currency(
      locale: Localizations.localeOf(context).toString(),
      symbol: '€',
      decimalDigits: 2,
    ).format(cents / 100);

String _brandName(AppLocalizations l, CardBrand brand) => switch (brand) {
      CardBrand.visa => 'Visa',
      CardBrand.mastercard => 'Mastercard',
      CardBrand.amex => 'American Express',
      CardBrand.unknown => l.premiumCardBrandUnknown,
    };

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Carte d'un bloc de l'écran Premium.
class _PremiumCard extends StatelessWidget {
  const _PremiumCard({required this.child, this.highlight = false});

  final Widget child;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: highlight
            ? scheme.primaryContainer.withValues(alpha: 0.55)
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlight ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      child: child,
    );
  }
}

/// Texte de statut de l'offre (titre + détail) pour l'état courant.
({String title, String? detail}) premiumStatusText(
  BuildContext context,
  PremiumState state,
  DateTime now,
) {
  final l = AppLocalizations.of(context);
  switch (state.statusAt(now)) {
    case PremiumStatus.none:
      return (title: l.premiumStatusNone, detail: null);
    case PremiumStatus.trial:
      return (
        title: l.premiumStatusTrial,
        detail: '${l.premiumDaysLeft(state.trialDaysLeftAt(now))} · '
            '${l.premiumTrialEndsOn(_date(context, state.trialEndsAt!))}',
      );
    case PremiumStatus.trialExpired:
      return (title: l.premiumStatusTrialExpired, detail: null);
    case PremiumStatus.subscribed:
      return (
        title: l.premiumStatusSubscribed,
        detail: '${l.premiumDaysLeft(state.subscriptionDaysLeftAt(now))} · '
            '${l.premiumSubscribedUntil(_date(context, state.subscribedUntil!))}',
      );
    case PremiumStatus.subscriptionExpired:
      return (title: l.premiumStatusSubscriptionExpired, detail: null);
  }
}

// ─── Mon offre ──────────────────────────────────────────────────────────

class PremiumOverviewSection extends ConsumerWidget {
  const PremiumOverviewSection({super.key, required this.onNeedPayment});

  /// Souscription sans carte : renvoie vers la section « Paiement ».
  final VoidCallback onNeedPayment;

  Future<void> _subscribe(
    BuildContext context,
    WidgetRef ref,
    PremiumPlan plan,
  ) async {
    final l = AppLocalizations.of(context);
    if (ref.read(premiumProvider).paymentMethod == null) {
      _snack(context, l.premiumPaymentNoCard);
      onNeedPayment();
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(width: 18),
                Flexible(child: Text(l.premiumPaymentProcessing)),
              ],
            ),
          ),
        ),
      ),
    );
    final result = await ref.read(premiumProvider.notifier).subscribe(plan);
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            result.success
                ? l.premiumPaymentSuccess
                : result.failure == PaymentFailure.declined
                    ? l.premiumPaymentDeclined
                    : l.premiumPaymentNoCard,
          ),
        ),
      );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l.premiumCancelConfirmTitle),
        content: Text(l.premiumCancelConfirmBody),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l.premiumCancelAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(premiumProvider.notifier).cancelSubscription();
    if (context.mounted) _snack(context, l.premiumCancelled);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(premiumProvider);
    final notifier = ref.read(premiumProvider.notifier);
    final now = notifier.now;
    final status = state.statusAt(now);
    final text = premiumStatusText(context, state, now);
    final active = status == PremiumStatus.trial ||
        status == PremiumStatus.subscribed;
    final yearlyFull = PremiumPlan.monthly.priceCents * 12;
    final yearlySaving =
        ((1 - PremiumPlan.yearly.priceCents / yearlyFull) * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PremiumCard(
          highlight: active,
          child: Row(
            children: [
              Icon(
                Icons.workspace_premium_rounded,
                size: 44,
                color: active ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text.title,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (text.detail != null) ...[
                      const SizedBox(height: 4),
                      Text(text.detail!, style: textTheme.bodyMedium),
                    ],
                    if (state.viaPromo && status == PremiumStatus.subscribed)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          l.premiumViaPromo,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.tertiary,
                          ),
                        ),
                      ),
                    if (state.discountPercent > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          l.premiumDiscountApplied(state.discountPercent),
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.tertiary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (status == PremiumStatus.none)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: FilledButton(
                    autofocus: true,
                    onPressed: () async {
                      await notifier.startTrial();
                      if (context.mounted) {
                        _snack(context, l.premiumTrialStarted);
                      }
                    },
                    child: Text(l.premiumTrialStart),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 4),
          child: Text(
            l.premiumChoosePlan,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        for (final plan in PremiumPlan.values)
          _PlanCard(
            plan: plan,
            discountPercent: state.discountPercent,
            saving: plan == PremiumPlan.yearly ? yearlySaving : null,
            current: status == PremiumStatus.subscribed && state.plan == plan,
            onSubscribe: () => _subscribe(context, ref, plan),
          ),
        if (status == PremiumStatus.subscribed)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _cancel(context, ref),
              icon: const Icon(Icons.cancel_outlined),
              label: Text(l.premiumCancelAction),
            ),
          ),
        const SizedBox(height: 18),
        _PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.premiumToolsTitle,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l.premiumToolsClock(_date(context, now)),
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final days in const [1, 7, 30])
                    OutlinedButton(
                      onPressed: () => notifier.advanceDays(days),
                      child: Text(l.premiumToolsAdvance(days)),
                    ),
                  OutlinedButton(
                    onPressed: () async {
                      await notifier.resetAll();
                      if (context.mounted) _snack(context, l.premiumToolsResetDone);
                    },
                    child: Text(l.premiumToolsReset),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.discountPercent,
    required this.onSubscribe,
    required this.current,
    this.saving,
  });

  final PremiumPlan plan;
  final int discountPercent;
  final int? saving;
  final bool current;
  final VoidCallback onSubscribe;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final monthly = plan == PremiumPlan.monthly;
    final price = _price(context, plan.discountedCents(discountPercent));
    final fullPrice = _price(context, plan.priceCents);
    return _PremiumCard(
      highlight: current,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      monthly ? l.premiumPlanMonthly : l.premiumPlanYearly,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (saving != null && saving! > 0) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          l.premiumYearlySaving(saving!),
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onTertiaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    children: [
                      if (discountPercent > 0)
                        TextSpan(
                          text: '${monthly ? l.premiumPriceMonthly(fullPrice) : l.premiumPriceYearly(fullPrice)}  ',
                          style: const TextStyle(
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      TextSpan(
                        text: monthly
                            ? l.premiumPriceMonthly(price)
                            : l.premiumPriceYearly(price),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: onSubscribe,
            child: Text(l.premiumSubscribeAction(price)),
          ),
        ],
      ),
    );
  }
}

// ─── Essai gratuit ──────────────────────────────────────────────────────

class PremiumTrialSection extends ConsumerWidget {
  const PremiumTrialSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(premiumProvider);
    final notifier = ref.read(premiumProvider.notifier);
    final now = notifier.now;
    final status = state.statusAt(now);
    final total = kPremiumTrialDays + state.trialBonusDays;
    final left = state.trialDaysLeftAt(now);
    final day = (total - left + 1).clamp(1, total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PremiumCard(
          highlight: status == PremiumStatus.trial,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.premiumTrialTitle,
                style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(l.premiumTrialBody, style: textTheme.bodyMedium),
              if (state.trialStartedAt != null) ...[
                const SizedBox(height: 14),
                if (status == PremiumStatus.trial) ...[
                  LinearProgressIndicator(
                    value: (total - left) / total,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${l.premiumTrialProgress(day, total)} · '
                    '${l.premiumDaysLeft(left)}',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l.premiumTrialEndsOn(_date(context, state.trialEndsAt!)),
                    style: textTheme.bodySmall,
                  ),
                ] else
                  Text(
                    l.premiumTrialAlreadyUsed,
                    style: textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.tertiary,
                    ),
                  ),
              ],
              if (state.trialStartedAt == null) ...[
                const SizedBox(height: 16),
                FilledButton(
                  autofocus: true,
                  onPressed: () async {
                    await notifier.startTrial();
                    if (context.mounted) _snack(context, l.premiumTrialStarted);
                  },
                  child: Text(l.premiumTrialStart),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Paiement ───────────────────────────────────────────────────────────

class _CardNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = CardValidator.formatNumber(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = CardValidator.formatExpiry(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class PremiumPaymentSection extends ConsumerStatefulWidget {
  const PremiumPaymentSection({super.key});

  @override
  ConsumerState<PremiumPaymentSection> createState() =>
      _PremiumPaymentSectionState();
}

class _PremiumPaymentSectionState extends ConsumerState<PremiumPaymentSection> {
  final _number = TextEditingController();
  final _holder = TextEditingController();
  final _expiry = TextEditingController();
  final _cvc = TextEditingController();
  Map<String, CardFieldError> _errors = const {};

  @override
  void dispose() {
    _number.dispose();
    _holder.dispose();
    _expiry.dispose();
    _cvc.dispose();
    super.dispose();
  }

  String? _error(String field, AppLocalizations l) {
    return switch (_errors[field]) {
      CardFieldError.numberInvalid => l.premiumCardErrorNumber,
      CardFieldError.holderMissing => l.premiumCardErrorHolder,
      CardFieldError.expiryInvalid => l.premiumCardErrorExpiry,
      CardFieldError.expiryPast => l.premiumCardErrorExpired,
      CardFieldError.cvcInvalid => l.premiumCardErrorCvc,
      null => null,
    };
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final errors = await ref.read(premiumProvider.notifier).savePaymentMethod(
          CardInput(
            number: _number.text,
            holder: _holder.text,
            expiry: _expiry.text,
            cvc: _cvc.text,
          ),
        );
    if (!mounted) return;
    setState(() => _errors = errors);
    if (errors.isEmpty) {
      _number.clear();
      _holder.clear();
      _expiry.clear();
      _cvc.clear();
      _snack(context, l.premiumCardSaved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final method = ref.watch(premiumProvider).paymentMethod;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PremiumCard(
          highlight: method != null,
          child: Row(
            children: [
              Icon(
                Icons.credit_card_rounded,
                size: 40,
                color: method != null ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: method == null
                    ? Text(l.premiumPaymentNone, style: textTheme.titleMedium)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.premiumCardEnding(
                              _brandName(l, method.brand),
                              method.last4,
                            ),
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${method.holder} · '
                            '${l.premiumCardExpires(method.expiryLabel)}',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
              ),
              if (method != null)
                OutlinedButton(
                  onPressed: () async {
                    await ref
                        .read(premiumProvider.notifier)
                        .removePaymentMethod();
                    if (context.mounted) _snack(context, l.premiumCardRemoved);
                  },
                  child: Text(l.premiumCardRemove),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10, top: 2),
          child: Text(
            l.premiumPaymentTitle,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        DpadFormField(
          controller: _number,
          label: l.premiumCardNumber,
          keyboardType: TextInputType.number,
          inputFormatters: [_CardNumberFormatter()],
          errorText: _error('number', l),
        ),
        const SizedBox(height: 12),
        DpadFormField(
          controller: _holder,
          label: l.premiumCardHolder,
          errorText: _error('holder', l),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DpadFormField(
                controller: _expiry,
                label: l.premiumCardExpiry,
                keyboardType: TextInputType.number,
                inputFormatters: [_ExpiryFormatter()],
                errorText: _error('expiry', l),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DpadFormField(
                controller: _cvc,
                label: l.premiumCardCvc,
                keyboardType: TextInputType.number,
                obscureText: true,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ],
                textInputAction: TextInputAction.done,
                errorText: _error('cvc', l),
                onSubmitted: (_) => _save(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_rounded),
            label: Text(l.premiumCardSave),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          l.premiumCardNote,
          style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

// ─── Code promo ─────────────────────────────────────────────────────────

class PremiumPromoSection extends ConsumerStatefulWidget {
  const PremiumPromoSection({super.key});

  @override
  ConsumerState<PremiumPromoSection> createState() =>
      _PremiumPromoSectionState();
}

class _PremiumPromoSectionState extends ConsumerState<PremiumPromoSection> {
  final _code = TextEditingController();
  String? _message;
  bool _success = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  String _effect(AppLocalizations l, PromoOffer offer) => switch (offer.kind) {
        PromoKind.trialExtension => l.premiumPromoResultTrial(offer.value),
        PromoKind.discount => l.premiumPromoResultDiscount(offer.value),
        PromoKind.freePeriod => l.premiumPromoResultFree(offer.value),
      };

  Future<void> _apply() async {
    final l = AppLocalizations.of(context);
    if (_code.text.trim().isEmpty) return;
    final result =
        await ref.read(premiumProvider.notifier).redeem(_code.text);
    if (!mounted) return;
    setState(() {
      _success = result.applied;
      _message = switch (result.outcome) {
        PromoOutcome.applied => _effect(l, result.offer!),
        PromoOutcome.unknown => l.premiumPromoUnknown,
        PromoOutcome.alreadyUsed => l.premiumPromoUsed,
        PromoOutcome.notApplicable => l.premiumPromoNotApplicable,
      };
      if (result.applied) _code.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final redeemed = ref.watch(premiumProvider).redeemed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.premiumPromoTitle,
                style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DpadFormField(
                      controller: _code,
                      label: l.premiumPromoHint,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[A-Za-z0-9\- ]'),
                        ),
                        UpperCaseTextFormatter(),
                      ],
                      onSubmitted: (_) => _apply(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: FilledButton(
                      onPressed: _apply,
                      child: Text(l.premiumPromoApply),
                    ),
                  ),
                ],
              ),
              if (_message != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      _success ? Icons.check_circle_rounded : Icons.error_rounded,
                      color: _success ? scheme.primary : scheme.error,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _message!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: _success ? scheme.primary : scheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                l.premiumPromoDemo(
                  PromoCatalog.offers.map((o) => o.code).join(', '),
                ),
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 2),
          child: Text(
            l.premiumPromoHistory,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        if (redeemed.isEmpty)
          Text(l.premiumPromoNone, style: textTheme.bodyMedium)
        else
          for (final used in redeemed.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(Icons.local_offer_rounded, size: 18),
                  const SizedBox(width: 10),
                  Text(
                    used.code,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${PromoCatalog.find(used.code) == null ? '' : '${_effect(l, PromoCatalog.find(used.code)!)} · '}'
                      '${_date(context, used.at)}',
                      style: textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// Met la saisie en majuscules (les codes promo ne sont pas sensibles à la casse).
class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
