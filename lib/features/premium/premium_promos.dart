import 'package:orbit_3d_flutter/features/premium/premium_models.dart';

enum PromoKind {
  /// Ajoute des jours à l'essai gratuit.
  trialExtension,

  /// Réduction (en %) sur le prochain paiement.
  discount,

  /// Période d'abonnement offerte, sans paiement.
  freePeriod,
}

class PromoOffer {
  const PromoOffer(this.code, this.kind, this.value);

  final String code;
  final PromoKind kind;

  /// Jours (essai, période offerte) ou pourcentage (réduction).
  final int value;
}

/// Codes promotionnels de démonstration : la liste est locale, aucun serveur.
abstract final class PromoCatalog {
  static const offers = <PromoOffer>[
    PromoOffer('ORBIT14', PromoKind.trialExtension, 14),
    PromoOffer('BIENVENUE', PromoKind.trialExtension, 7),
    PromoOffer('ORBIT50', PromoKind.discount, 50),
    PromoOffer('ORBITFREE', PromoKind.freePeriod, 30),
  ];

  /// Majuscules, sans espaces ni tirets : « orbit-14 » équivaut à « ORBIT14 ».
  static String normalize(String input) =>
      input.toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');

  static PromoOffer? find(String input) {
    final code = normalize(input);
    for (final offer in offers) {
      if (offer.code == code) return offer;
    }
    return null;
  }
}

enum PromoOutcome {
  applied,
  unknown,
  alreadyUsed,

  /// Sans effet dans l'état actuel (par exemple une prolongation d'essai
  /// pendant une formule payante).
  notApplicable,
}

class PromoResult {
  const PromoResult(this.outcome, {this.offer});

  final PromoOutcome outcome;
  final PromoOffer? offer;

  bool get applied => outcome == PromoOutcome.applied;
}

/// Résultat de la tentative de paiement.
enum PaymentFailure { declined, noPaymentMethod }

class PaymentResult {
  const PaymentResult.success(this.transactionId) : failure = null;
  const PaymentResult.failed(this.failure) : transactionId = null;

  final String? transactionId;
  final PaymentFailure? failure;

  bool get success => failure == null;
}

/// Passerelle de paiement **fictive** : aucun montant n'est débité, aucune
/// donnée ne quitte l'appareil. Comme les cartes de test des vrais
/// prestataires, un numéro finissant par 0002 est refusé.
class FakePaymentGateway {
  const FakePaymentGateway({this.latency = const Duration(milliseconds: 1200)});

  final Duration latency;

  /// Dernier chiffre « refusé » : voir [PaymentFailure.declined].
  static const declinedLast4 = '0002';

  Future<PaymentResult> charge({
    required int amountCents,
    required SavedPaymentMethod method,
  }) async {
    await Future<void>.delayed(latency);
    if (method.last4 == declinedLast4) {
      return const PaymentResult.failed(PaymentFailure.declined);
    }
    return PaymentResult.success(
      'SIM-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}',
    );
  }
}
