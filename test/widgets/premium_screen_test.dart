import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/features/premium/premium_card.dart';
import 'package:orbit_3d_flutter/features/premium/premium_promos.dart';
import 'package:orbit_3d_flutter/features/premium/premium_screen.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/premium_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _clock = DateTime(2026, 1, 15, 10);

Future<ProviderContainer> _open(
  WidgetTester tester, {
  bool tv = false,
  String section = 'overview',
}) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final tvMode = TvModeNotifier();
  if (tv) tvMode.enable();
  addTearDown(tvMode.dispose);
  final router = GoRouter(
    initialLocation: '/premium',
    routes: [
      GoRoute(path: '/settings', builder: (_, __) => const Scaffold()),
      GoRoute(
        path: '/premium',
        builder: (_, __) => PremiumScreen(initialSection: section),
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer(
    overrides: [
      tvModeNotifierProvider.overrideWithValue(tvMode),
      premiumClockProvider.overrideWithValue(() => _clock),
      premiumGatewayProvider.overrideWithValue(
        const FakePaymentGateway(latency: Duration(milliseconds: 10)),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('fr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text).hitTestable();
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _subscribeMonthly(WidgetTester tester) async {
  final button = find.textContaining('S’abonner').hitTestable().first;
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String text) async {
  final field = find.widgetWithText(TextField, label);
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pump();
}

Future<void> _preloadCard(
  WidgetTester tester,
  ProviderContainer container, {
  String number = '4242424242424242',
}) async {
  final errors = await container.read(premiumProvider.notifier).savePaymentMethod(
        CardInput(
          number: number,
          holder: 'Ada Lovelace',
          expiry: '12/30',
          cvc: '123',
        ),
      );
  expect(errors, isEmpty);
  await tester.pumpAndSettle();
}

Future<void> _saveCard(
  WidgetTester tester, {
  String number = '4242424242424242',
}) async {
  await _enter(tester, 'Numéro de carte', number);
  await _enter(tester, 'Titulaire de la carte', 'Ada Lovelace');
  await _enter(tester, 'Échéance (MM/AA)', '1230');
  await _enter(tester, 'Cryptogramme', '123');
  await _tapText(tester, 'Enregistrer la carte');
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('démarre l\'essai de 14 jours', (tester) async {
    await _open(tester);
    expect(find.text('Aucune offre active'), findsOneWidget);

    await _tapText(tester, 'Démarrer l’essai gratuit');

    expect(find.text('Essai gratuit en cours'), findsOneWidget);
    expect(find.textContaining('14 jours restants'), findsOneWidget);
    expect(find.text('Démarrer l’essai gratuit'), findsNothing);
  });

  testWidgets('code promo : appliqué, inconnu puis déjà utilisé',
      (tester) async {
    final container = await _open(tester, section: 'promo');

    await _enter(tester, 'Saisissez votre code', 'orbit14');
    await _tapText(tester, 'Appliquer');
    expect(find.text('14 jours ajoutés à l’essai'), findsOneWidget);
    expect(container.read(premiumProvider).trialBonusDays, 14);

    await _enter(tester, 'Saisissez votre code', 'zzz');
    await _tapText(tester, 'Appliquer');
    expect(find.text('Code inconnu'), findsOneWidget);

    await _enter(tester, 'Saisissez votre code', 'ORBIT-14');
    await _tapText(tester, 'Appliquer');
    expect(find.text('Code déjà utilisé sur cet appareil'), findsOneWidget);
    expect(container.read(premiumProvider).trialBonusDays, 14);
  });

  testWidgets('carte invalide : erreurs par champ, rien d\'enregistré',
      (tester) async {
    final container = await _open(tester, section: 'payment');

    await _enter(tester, 'Numéro de carte', '4242424242424241');
    await _tapText(tester, 'Enregistrer la carte');

    expect(find.text('Numéro de carte invalide'), findsOneWidget);
    expect(find.text('Nom du titulaire requis'), findsOneWidget);
    expect(find.text('Échéance invalide (MM/AA)'), findsOneWidget);
    expect(find.text('Cryptogramme invalide'), findsOneWidget);
    expect(container.read(premiumProvider).paymentMethod, isNull);
  });

  testWidgets('carte valide : seuls marque et 4 derniers chiffres conservés',
      (tester) async {
    final container = await _open(tester, section: 'payment');

    await _saveCard(tester);

    expect(find.text('Visa se terminant par 4242'), findsOneWidget);
    final saved = container.read(premiumProvider).paymentMethod!;
    expect(saved.last4, '4242');
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(PremiumNotifier.prefsKey)!;
    expect(stored, isNot(contains('4242424242424242')));
    expect(stored, isNot(contains('123"')));
  });

  testWidgets('abonnement sans carte : renvoie vers le paiement',
      (tester) async {
    await _open(tester);

    await _subscribeMonthly(tester);

    expect(find.text('Aucune carte enregistrée'), findsOneWidget);
    expect(find.text('Enregistrer la carte'), findsOneWidget);
  });

  testWidgets('abonnement avec carte : paiement accepté puis résiliation',
      (tester) async {
    final container = await _open(tester);
    await _preloadCard(tester, container);
    await _subscribeMonthly(tester);

    expect(find.text('Orbit Premium actif'), findsOneWidget);
    expect(find.textContaining('30 jours restants'), findsOneWidget);

    await _tapText(tester, 'Résilier l’abonnement');
    await _tapText(tester, 'Résilier l’abonnement');
    expect(find.text('Orbit Premium actif'), findsNothing);
    expect(find.text('Aucune offre active'), findsOneWidget);
  });

  testWidgets('abonnement : carte refusée (finissant par 0002)',
      (tester) async {
    final container = await _open(tester);
    await _preloadCard(tester, container, number: '4000000000000002');
    await _subscribeMonthly(tester);

    expect(find.text('Carte refusée (simulation).'), findsOneWidget);
    expect(find.text('Orbit Premium actif'), findsNothing);
    expect(container.read(premiumProvider).subscribedUntil, isNull);
  });

  testWidgets('outil de simulation : l\'essai expire après 14 jours',
      (tester) async {
    await _open(tester);
    await _tapText(tester, 'Démarrer l’essai gratuit');

    await _tapText(tester, 'Avancer de 30 jours');

    expect(find.text('Essai gratuit terminé'), findsOneWidget);
  });

  testWidgets('télécommande : le rail change de section avec OK',
      (tester) async {
    await _open(tester, tv: true);
    expect(find.text('Aucune offre active'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('14 jours d’essai gratuit'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Aucune carte enregistrée'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Aucune offre active'), findsOneWidget);
  });
}
