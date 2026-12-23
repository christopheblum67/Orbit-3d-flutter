import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/features/premium/premium_card.dart';
import 'package:orbit_3d_flutter/features/premium/premium_models.dart';
import 'package:orbit_3d_flutter/features/premium/premium_promos.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Horloge de l'offre Premium (substituable en test).
final premiumClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Passerelle de paiement fictive.
final premiumGatewayProvider =
    Provider<FakePaymentGateway>((ref) => const FakePaymentGateway());

final premiumProvider =
    NotifierProvider<PremiumNotifier, PremiumState>(PremiumNotifier.new);

/// Essai gratuit, moyen de paiement, formules et codes promo — **simulation
/// locale** : rien n'est facturé et aucune fonctionnalité n'est verrouillée.
class PremiumNotifier extends Notifier<PremiumState> {
  static const prefsKey = 'orbit_premium_v1';

  @override
  PremiumState build() {
    Future<void>.microtask(load);
    return const PremiumState();
  }

  /// Heure courante, décalée par l'outil de simulation.
  DateTime get now => ref
      .read(premiumClockProvider)()
      .add(Duration(days: state.simulatedDays));

  PremiumStatus get status => state.statusAt(now);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    state = PremiumState.decode(prefs.getString(prefsKey));
  }

  Future<void> _commit(PremiumState next) async {
    state = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, next.encode());
  }

  /// Démarre l'essai de 14 jours ; un seul essai par appareil.
  Future<bool> startTrial() async {
    if (state.trialStartedAt != null) return false;
    await _commit(state.copyWith(trialStartedAt: now));
    return true;
  }

  /// Enregistre la carte (marque, 4 derniers chiffres, échéance) si la saisie
  /// est valide ; renvoie sinon les erreurs par champ.
  Future<Map<String, CardFieldError>> savePaymentMethod(CardInput input) async {
    final errors = CardValidator.validate(input, now);
    if (errors.isNotEmpty) return errors;
    await _commit(
      state.copyWith(paymentMethod: CardValidator.toSaved(input, now)),
    );
    return const {};
  }

  Future<void> removePaymentMethod() =>
      _commit(state.copyWith(clearPaymentMethod: true));

  /// Souscrit à [plan] avec le moyen de paiement enregistré (paiement fictif).
  Future<PaymentResult> subscribe(PremiumPlan plan) async {
    final method = state.paymentMethod;
    if (method == null) {
      return const PaymentResult.failed(PaymentFailure.noPaymentMethod);
    }
    final amount = plan.discountedCents(state.discountPercent);
    final result = await ref
        .read(premiumGatewayProvider)
        .charge(amountCents: amount, method: method);
    if (!result.success) return result;
    final current = now;
    final until = state.statusAt(current) == PremiumStatus.subscribed
        ? state.subscribedUntil!
        : current;
    await _commit(
      state.withSubscription(
        plan: plan,
        until: until.add(Duration(days: plan.periodDays)),
        viaPromo: false,
        // La réduction d'un code promo ne sert qu'une fois.
        discountPercent: 0,
      ),
    );
    return result;
  }

  Future<void> cancelSubscription() =>
      _commit(state.copyWith(clearSubscription: true));

  /// Applique un code promo ; chaque code ne sert qu'une fois par appareil.
  Future<PromoResult> redeem(String input) async {
    final offer = PromoCatalog.find(input);
    if (offer == null) return const PromoResult(PromoOutcome.unknown);
    if (state.hasCode(offer.code)) {
      return PromoResult(PromoOutcome.alreadyUsed, offer: offer);
    }
    final current = now;
    final paid = state.statusAt(current) == PremiumStatus.subscribed;
    final used = [...state.redeemed, RedeemedPromo(code: offer.code, at: current)];
    final PremiumState next;
    switch (offer.kind) {
      case PromoKind.trialExtension:
        if (paid) return PromoResult(PromoOutcome.notApplicable, offer: offer);
        next = state.copyWith(
          trialBonusDays: state.trialBonusDays + offer.value,
          redeemed: used,
        );
      case PromoKind.discount:
        next = state.copyWith(
          discountPercent: offer.value > state.discountPercent
              ? offer.value
              : state.discountPercent,
          redeemed: used,
        );
      case PromoKind.freePeriod:
        final base = paid ? state.subscribedUntil! : current;
        next = state
            .withSubscription(
              plan: paid ? state.plan : null,
              until: base.add(Duration(days: offer.value)),
              viaPromo: paid ? state.viaPromo : true,
            )
            .copyWith(redeemed: used);
    }
    await _commit(next);
    return PromoResult(PromoOutcome.applied, offer: offer);
  }

  /// Outil de simulation : avance l'horloge de l'offre (tester la fin d'essai).
  Future<void> advanceDays(int days) =>
      _commit(state.copyWith(simulatedDays: state.simulatedDays + days));

  /// Outil de simulation : efface l'essai, la formule, la carte et les codes.
  Future<void> resetAll() async {
    state = const PremiumState(loaded: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsKey);
  }
}
