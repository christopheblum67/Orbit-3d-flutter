import 'dart:convert';

/// Durée de l'essai gratuit, en jours.
const int kPremiumTrialDays = 14;

/// Formules d'abonnement (prix indicatifs, aucun paiement réel).
enum PremiumPlan {
  monthly(priceCents: 499, periodDays: 30),
  yearly(priceCents: 3999, periodDays: 365);

  const PremiumPlan({required this.priceCents, required this.periodDays});

  final int priceCents;
  final int periodDays;

  /// Prix en centimes après une réduction de [percent] %.
  int discountedCents(int percent) =>
      (priceCents * (100 - percent.clamp(0, 100)) / 100).round();
}

enum PremiumStatus {
  /// Aucun essai commencé.
  none,

  /// Essai gratuit en cours.
  trial,

  /// Essai terminé, aucune formule.
  trialExpired,

  /// Formule active (payée ou offerte par un code promo).
  subscribed,

  /// Formule arrivée à échéance.
  subscriptionExpired,
}

enum CardBrand { visa, mastercard, amex, unknown }

/// Moyen de paiement enregistré. Seuls la marque, les 4 derniers chiffres et
/// l'échéance sont conservés : ni le numéro complet ni le cryptogramme.
class SavedPaymentMethod {
  const SavedPaymentMethod({
    required this.brand,
    required this.last4,
    required this.expMonth,
    required this.expYear,
    required this.holder,
  });

  final CardBrand brand;
  final String last4;
  final int expMonth;
  final int expYear;
  final String holder;

  String get expiryLabel =>
      '${expMonth.toString().padLeft(2, '0')}/${(expYear % 100).toString().padLeft(2, '0')}';

  Map<String, Object?> toJson() => {
        'brand': brand.name,
        'last4': last4,
        'expMonth': expMonth,
        'expYear': expYear,
        'holder': holder,
      };

  static SavedPaymentMethod? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final last4 = raw['last4'];
    final month = raw['expMonth'];
    final year = raw['expYear'];
    if (last4 is! String || month is! int || year is! int) return null;
    return SavedPaymentMethod(
      brand: CardBrand.values.firstWhere(
        (b) => b.name == raw['brand'],
        orElse: () => CardBrand.unknown,
      ),
      last4: last4,
      expMonth: month,
      expYear: year,
      holder: (raw['holder'] as String?) ?? '',
    );
  }
}

/// Code promotionnel déjà utilisé sur cet appareil.
class RedeemedPromo {
  const RedeemedPromo({required this.code, required this.at});

  final String code;
  final DateTime at;

  Map<String, Object?> toJson() => {'code': code, 'at': at.toIso8601String()};

  static RedeemedPromo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code'];
    final at = DateTime.tryParse('${raw['at']}');
    if (code is! String || at == null) return null;
    return RedeemedPromo(code: code, at: at);
  }
}

/// État de l'offre Orbit Premium de cet appareil (simulation locale).
class PremiumState {
  const PremiumState({
    this.loaded = false,
    this.trialStartedAt,
    this.trialBonusDays = 0,
    this.plan,
    this.subscribedUntil,
    this.viaPromo = false,
    this.discountPercent = 0,
    this.paymentMethod,
    this.redeemed = const [],
    this.simulatedDays = 0,
  });

  /// Faux tant que l'état enregistré n'est pas relu.
  final bool loaded;
  final DateTime? trialStartedAt;

  /// Jours ajoutés à l'essai par des codes promo.
  final int trialBonusDays;
  final PremiumPlan? plan;
  final DateTime? subscribedUntil;

  /// La formule active vient d'un code promo (aucun paiement).
  final bool viaPromo;

  /// Réduction (en %) d'un code promo, appliquée au prochain paiement.
  final int discountPercent;
  final SavedPaymentMethod? paymentMethod;
  final List<RedeemedPromo> redeemed;

  /// Jours « avancés » par l'outil de simulation (tester la fin d'essai).
  final int simulatedDays;

  DateTime? get trialEndsAt => trialStartedAt?.add(
        Duration(days: kPremiumTrialDays + trialBonusDays),
      );

  PremiumStatus statusAt(DateTime now) {
    final until = subscribedUntil;
    if (until != null) {
      return now.isBefore(until)
          ? PremiumStatus.subscribed
          : PremiumStatus.subscriptionExpired;
    }
    final end = trialEndsAt;
    if (end == null) return PremiumStatus.none;
    return now.isBefore(end) ? PremiumStatus.trial : PremiumStatus.trialExpired;
  }

  /// Jours restants (arrondis au supérieur) avant la fin de l'essai.
  int trialDaysLeftAt(DateTime now) {
    final end = trialEndsAt;
    if (end == null || !now.isBefore(end)) return 0;
    return _ceilDays(end.difference(now));
  }

  /// Jours restants avant l'échéance de la formule active.
  int subscriptionDaysLeftAt(DateTime now) {
    final until = subscribedUntil;
    if (until == null || !now.isBefore(until)) return 0;
    return _ceilDays(until.difference(now));
  }

  bool hasCode(String code) => redeemed.any((r) => r.code == code);

  /// Même état avec une formule active (payée, ou offerte si [viaPromo]).
  PremiumState withSubscription({
    PremiumPlan? plan,
    required DateTime until,
    required bool viaPromo,
    int? discountPercent,
  }) {
    return PremiumState(
      loaded: loaded,
      trialStartedAt: trialStartedAt,
      trialBonusDays: trialBonusDays,
      plan: plan,
      subscribedUntil: until,
      viaPromo: viaPromo,
      discountPercent: discountPercent ?? this.discountPercent,
      paymentMethod: paymentMethod,
      redeemed: redeemed,
      simulatedDays: simulatedDays,
    );
  }

  static int _ceilDays(Duration d) =>
      (d.inSeconds / Duration.secondsPerDay).ceil();

  PremiumState copyWith({
    bool? loaded,
    DateTime? trialStartedAt,
    int? trialBonusDays,
    PremiumPlan? plan,
    DateTime? subscribedUntil,
    bool? viaPromo,
    int? discountPercent,
    SavedPaymentMethod? paymentMethod,
    bool clearPaymentMethod = false,
    bool clearSubscription = false,
    List<RedeemedPromo>? redeemed,
    int? simulatedDays,
  }) {
    return PremiumState(
      loaded: loaded ?? this.loaded,
      trialStartedAt: trialStartedAt ?? this.trialStartedAt,
      trialBonusDays: trialBonusDays ?? this.trialBonusDays,
      plan: clearSubscription ? null : (plan ?? this.plan),
      subscribedUntil: clearSubscription
          ? null
          : (subscribedUntil ?? this.subscribedUntil),
      viaPromo: clearSubscription ? false : (viaPromo ?? this.viaPromo),
      discountPercent: discountPercent ?? this.discountPercent,
      paymentMethod:
          clearPaymentMethod ? null : (paymentMethod ?? this.paymentMethod),
      redeemed: redeemed ?? this.redeemed,
      simulatedDays: simulatedDays ?? this.simulatedDays,
    );
  }

  String encode() => jsonEncode({
        'v': 1,
        'trialStartedAt': trialStartedAt?.toIso8601String(),
        'trialBonusDays': trialBonusDays,
        'plan': plan?.name,
        'subscribedUntil': subscribedUntil?.toIso8601String(),
        'viaPromo': viaPromo,
        'discountPercent': discountPercent,
        'paymentMethod': paymentMethod?.toJson(),
        'redeemed': [for (final r in redeemed) r.toJson()],
        'simulatedDays': simulatedDays,
      });

  /// État relu ; un contenu illisible retombe sur l'état vide (jamais d'erreur).
  static PremiumState decode(String? raw) {
    if (raw == null || raw.isEmpty) return const PremiumState(loaded: true);
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return const PremiumState(loaded: true);
      final redeemed = <RedeemedPromo>[
        if (map['redeemed'] is List)
          for (final r in map['redeemed'] as List)
            if (RedeemedPromo.fromJson(r) case final promo?) promo,
      ];
      return PremiumState(
        loaded: true,
        trialStartedAt: DateTime.tryParse('${map['trialStartedAt']}'),
        trialBonusDays: (map['trialBonusDays'] as int?) ?? 0,
        plan: PremiumPlan.values
            .where((p) => p.name == map['plan'])
            .firstOrNull,
        subscribedUntil: DateTime.tryParse('${map['subscribedUntil']}'),
        viaPromo: (map['viaPromo'] as bool?) ?? false,
        discountPercent: (map['discountPercent'] as int?) ?? 0,
        paymentMethod: SavedPaymentMethod.fromJson(map['paymentMethod']),
        redeemed: redeemed,
        simulatedDays: (map['simulatedDays'] as int?) ?? 0,
      );
    } catch (_) {
      return const PremiumState(loaded: true);
    }
  }
}
