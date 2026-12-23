import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/features/premium/premium_card.dart';
import 'package:orbit_3d_flutter/features/premium/premium_models.dart';
import 'package:orbit_3d_flutter/features/premium/premium_promos.dart';
import 'package:orbit_3d_flutter/providers/premium_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final start = DateTime(2026, 12, 23, 12);

  group('PremiumState', () {
    test('essai : jours restants arrondis au supérieur, puis expiré', () {
      final state = PremiumState(loaded: true, trialStartedAt: start);
      expect(state.statusAt(start), PremiumStatus.trial);
      expect(state.trialDaysLeftAt(start), 14);
      expect(state.trialDaysLeftAt(start.add(const Duration(hours: 1))), 14);
      expect(state.trialDaysLeftAt(start.add(const Duration(days: 13, hours: 1))), 1);
      final end = start.add(const Duration(days: 14));
      expect(state.statusAt(end), PremiumStatus.trialExpired);
      expect(state.trialDaysLeftAt(end), 0);
    });

    test('sans essai : aucun statut, aucun jour', () {
      const state = PremiumState(loaded: true);
      expect(state.statusAt(start), PremiumStatus.none);
      expect(state.trialDaysLeftAt(start), 0);
    });

    test('les jours bonus prolongent l\'essai', () {
      final state = PremiumState(
        loaded: true,
        trialStartedAt: start,
        trialBonusDays: 7,
      );
      expect(state.trialDaysLeftAt(start), 21);
    });

    test('formule active puis échue', () {
      final state = PremiumState(loaded: true, trialStartedAt: start)
          .withSubscription(
        plan: PremiumPlan.monthly,
        until: start.add(const Duration(days: 30)),
        viaPromo: false,
      );
      expect(state.statusAt(start), PremiumStatus.subscribed);
      expect(state.subscriptionDaysLeftAt(start), 30);
      expect(
        state.statusAt(start.add(const Duration(days: 31))),
        PremiumStatus.subscriptionExpired,
      );
    });

    test('sérialisation aller-retour et contenu illisible', () {
      final state = PremiumState(
        loaded: true,
        trialStartedAt: start,
        trialBonusDays: 7,
        discountPercent: 50,
        simulatedDays: 3,
        paymentMethod: const SavedPaymentMethod(
          brand: CardBrand.visa,
          last4: '4242',
          expMonth: 4,
          expYear: 2030,
          holder: 'Jean Test',
        ),
        redeemed: [RedeemedPromo(code: 'ORBIT50', at: start)],
      ).withSubscription(
        plan: PremiumPlan.yearly,
        until: start.add(const Duration(days: 365)),
        viaPromo: false,
      );
      final back = PremiumState.decode(state.encode());
      expect(back.trialStartedAt, start);
      expect(back.trialBonusDays, 7);
      expect(back.plan, PremiumPlan.yearly);
      expect(back.subscribedUntil, state.subscribedUntil);
      expect(back.discountPercent, 50);
      expect(back.simulatedDays, 3);
      expect(back.paymentMethod?.last4, '4242');
      expect(back.paymentMethod?.expiryLabel, '04/30');
      expect(back.redeemed.single.code, 'ORBIT50');
      expect(PremiumState.decode('pas du json').loaded, isTrue);
      expect(PremiumState.decode(null).trialStartedAt, isNull);
    });

    test('le numéro de carte complet n\'est jamais sérialisé', () {
      final json = PremiumState(
        loaded: true,
        paymentMethod: CardValidator.toSaved(
          const CardInput(
            number: '4242 4242 4242 4242',
            holder: 'Jean Test',
            expiry: '04/30',
            cvc: '123',
          ),
          start,
        ),
      ).encode();
      expect(json, isNot(contains('4242424242424242')));
      expect(json, isNot(contains('123')));
      expect(json, contains('4242'));
    });
  });

  group('CardValidator', () {
    test('marques, Luhn et mise en forme', () {
      expect(CardValidator.brandOf('4242 4242 4242 4242'), CardBrand.visa);
      expect(CardValidator.brandOf('5555555555554444'), CardBrand.mastercard);
      expect(CardValidator.brandOf('2223003122003222'), CardBrand.mastercard);
      expect(CardValidator.brandOf('378282246310005'), CardBrand.amex);
      expect(CardValidator.brandOf('6011'), CardBrand.unknown);
      expect(CardValidator.luhnValid('4242424242424242'), isTrue);
      expect(CardValidator.luhnValid('4242424242424241'), isFalse);
      expect(CardValidator.formatNumber('4242424242424242'), '4242 4242 4242 4242');
      expect(CardValidator.formatNumber('378282246310005'), '3782 822463 10005');
      expect(CardValidator.formatExpiry('0430'), '04/30');
      expect(CardValidator.formatExpiry('043'), '04/3');
    });

    test('saisie valide', () {
      expect(
        CardValidator.validate(
          const CardInput(
            number: '4242 4242 4242 4242',
            holder: 'Jean Test',
            expiry: '04/30',
            cvc: '123',
          ),
          start,
        ),
        isEmpty,
      );
    });

    test('erreurs champ par champ', () {
      final errors = CardValidator.validate(
        const CardInput(
          number: '4242 4242 4242 4241',
          holder: ' ',
          expiry: '13/30',
          cvc: '12',
        ),
        start,
      );
      expect(errors, {
        'number': CardFieldError.numberInvalid,
        'holder': CardFieldError.holderMissing,
        'expiry': CardFieldError.expiryInvalid,
        'cvc': CardFieldError.cvcInvalid,
      });
    });

    test('carte échue : valable jusqu\'à la fin du mois', () {
      CardInput card(String expiry) => CardInput(
            number: '4242424242424242',
            holder: 'Jean Test',
            expiry: expiry,
            cvc: '123',
          );
      expect(CardValidator.validate(card('11/26'), start)['expiry'],
          CardFieldError.expiryPast,);
      expect(CardValidator.validate(card('12/26'), start), isEmpty);
    });

    test('Amex : 15 chiffres et cryptogramme à 4 chiffres', () {
      const amex = CardInput(
        number: '3782 822463 10005',
        holder: 'Jean Test',
        expiry: '04/30',
        cvc: '1234',
      );
      expect(CardValidator.validate(amex, start), isEmpty);
      expect(
        CardValidator.validate(
          const CardInput(
            number: '3782 822463 10005',
            holder: 'Jean Test',
            expiry: '04/30',
            cvc: '123',
          ),
          start,
        ).keys,
        ['cvc'],
      );
    });
  });

  group('PromoCatalog', () {
    test('normalisation', () {
      expect(PromoCatalog.normalize(' orbit-14 '), 'ORBIT14');
      expect(PromoCatalog.find('bienvenue')?.value, 7);
      expect(PromoCatalog.find('inconnu'), isNull);
    });
  });

  group('PremiumNotifier', () {
    late DateTime clock;
    late ProviderContainer container;

    ProviderContainer build() => ProviderContainer(overrides: [
          premiumClockProvider.overrideWithValue(() => clock),
          premiumGatewayProvider.overrideWithValue(
            const FakePaymentGateway(latency: Duration.zero),
          ),
        ]);

    PremiumNotifier notifier() => container.read(premiumProvider.notifier);
    PremiumState state() => container.read(premiumProvider);

    Future<void> ready() async {
      await notifier().load();
    }

    const validCard = CardInput(
      number: '4242 4242 4242 4242',
      holder: 'Jean Test',
      expiry: '04/30',
      cvc: '123',
    );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      clock = start;
      container = build();
    });
    tearDown(() => container.dispose());

    test('l\'essai ne démarre qu\'une fois par appareil', () async {
      await ready();
      expect(await notifier().startTrial(), isTrue);
      expect(state().trialStartedAt, start);
      expect(notifier().status, PremiumStatus.trial);
      clock = start.add(const Duration(days: 20));
      expect(notifier().status, PremiumStatus.trialExpired);
      expect(await notifier().startTrial(), isFalse);
    });

    test('l\'état survit à un redémarrage', () async {
      await ready();
      await notifier().startTrial();
      await notifier().savePaymentMethod(validCard);
      container.dispose();
      container = build();
      await ready();
      expect(state().trialStartedAt, start);
      expect(state().paymentMethod?.last4, '4242');
    });

    test('un code d\'essai prolonge l\'essai, une seule fois', () async {
      await ready();
      await notifier().startTrial();
      final first = await notifier().redeem('orbit-14');
      expect(first.applied, isTrue);
      expect(state().trialDaysLeftAt(clock), 28);
      final again = await notifier().redeem('ORBIT14');
      expect(again.outcome, PromoOutcome.alreadyUsed);
      expect(state().trialDaysLeftAt(clock), 28);
      expect((await notifier().redeem('NOPE')).outcome, PromoOutcome.unknown);
    });

    test('des jours d\'essai peuvent être cumulés avant le démarrage',
        () async {
      await ready();
      await notifier().redeem('BIENVENUE');
      await notifier().startTrial();
      expect(state().trialDaysLeftAt(clock), 21);
    });

    test('un code d\'essai prolongé réactive un essai échu', () async {
      await ready();
      await notifier().startTrial();
      clock = start.add(const Duration(days: 15));
      expect(notifier().status, PremiumStatus.trialExpired);
      await notifier().redeem('ORBIT14');
      expect(notifier().status, PremiumStatus.trial);
    });

    test('souscrire exige une carte', () async {
      await ready();
      final result = await notifier().subscribe(PremiumPlan.monthly);
      expect(result.failure, PaymentFailure.noPaymentMethod);
      expect(notifier().status, PremiumStatus.none);
    });

    test('paiement accepté : formule active, échéance cumulée', () async {
      await ready();
      await notifier().savePaymentMethod(validCard);
      final result = await notifier().subscribe(PremiumPlan.monthly);
      expect(result.success, isTrue);
      expect(result.transactionId, startsWith('SIM-'));
      expect(notifier().status, PremiumStatus.subscribed);
      expect(state().subscriptionDaysLeftAt(clock), 30);
      await notifier().subscribe(PremiumPlan.yearly);
      expect(state().subscriptionDaysLeftAt(clock), 395);
      expect(state().plan, PremiumPlan.yearly);
    });

    test('carte refusée : aucune formule', () async {
      await ready();
      await notifier().savePaymentMethod(
        const CardInput(
          number: '4000 0000 0000 0002',
          holder: 'Jean Test',
          expiry: '04/30',
          cvc: '123',
        ),
      );
      final result = await notifier().subscribe(PremiumPlan.monthly);
      expect(result.failure, PaymentFailure.declined);
      expect(notifier().status, PremiumStatus.none);
    });

    test('la réduction ORBIT50 sert une fois, au prochain paiement', () async {
      await ready();
      await notifier().redeem('ORBIT50');
      expect(state().discountPercent, 50);
      expect(PremiumPlan.monthly.discountedCents(50), 250);
      await notifier().savePaymentMethod(validCard);
      await notifier().subscribe(PremiumPlan.monthly);
      expect(state().discountPercent, 0);
    });

    test('ORBITFREE offre 30 jours sans paiement', () async {
      await ready();
      final result = await notifier().redeem('ORBITFREE');
      expect(result.applied, isTrue);
      expect(notifier().status, PremiumStatus.subscribed);
      expect(state().viaPromo, isTrue);
      expect(state().plan, isNull);
      expect(state().subscriptionDaysLeftAt(clock), 30);
    });

    test('une prolongation d\'essai est sans objet pendant une formule payée',
        () async {
      await ready();
      await notifier().savePaymentMethod(validCard);
      await notifier().subscribe(PremiumPlan.monthly);
      final result = await notifier().redeem('ORBIT14');
      expect(result.outcome, PromoOutcome.notApplicable);
      expect(state().hasCode('ORBIT14'), isFalse);
    });

    test('résilier, avancer l\'horloge, réinitialiser', () async {
      await ready();
      await notifier().startTrial();
      await notifier().advanceDays(15);
      expect(notifier().status, PremiumStatus.trialExpired);
      await notifier().savePaymentMethod(validCard);
      await notifier().subscribe(PremiumPlan.monthly);
      await notifier().cancelSubscription();
      expect(notifier().status, PremiumStatus.trialExpired);
      await notifier().resetAll();
      expect(notifier().status, PremiumStatus.none);
      expect(state().paymentMethod, isNull);
      expect(state().simulatedDays, 0);
    });

    test('carte invalide : rien n\'est enregistré', () async {
      await ready();
      final errors = await notifier().savePaymentMethod(
        const CardInput(number: '1', holder: '', expiry: '', cvc: ''),
      );
      expect(errors.keys, containsAll(['number', 'holder', 'expiry', 'cvc']));
      expect(state().paymentMethod, isNull);
    });
  });
}
