import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orbit_3d_flutter/core/services/refresh_steps_controller.dart';
import 'package:orbit_3d_flutter/features/startup/widgets/refresh_progress_view.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations_fr.dart';

/// Écran de régénération des flux (démarrage **et** « Mettre à jour »).
///
/// Il ne doit afficher QUE le nom de l'application et la progression des
/// sections d'abonnement. Le carrousel de recommandations (« Pour vous ») a été
/// retiré : ces tests verrouillent son absence et la présence des informations
/// attendues, dans les deux orientations.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    int percent = 40,
    StartupStep? currentStep,
    Set<StartupStep> doneSteps = const {},
    bool isFinished = false,
    bool showBranding = true,
    List<StartupStep>? visibleSteps,
    String? failureMessage,
    VoidCallback? onOpenSubscriptions,
    Locale locale = const Locale('fr'),
    Size size = const Size(400, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            backgroundColor: Colors.black,
            body: RefreshProgressView(
              percent: percent,
              currentStep: currentStep,
              doneSteps: doneSteps,
              isFinished: isFinished,
              visibleSteps: visibleSteps,
              showBranding: showBranding,
              failureMessage: failureMessage,
              onOpenSubscriptions: onOpenSubscriptions,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('affiche « Orbit IPTV » et le texte de mise à jour',
      (tester) async {
    await pump(tester, percent: 40, currentStep: StartupStep.movies);

    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == 'ORBIT IPTV',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(AppLocalizationsFr().updatingMediaContent),
      findsOneWidget,
    );
    expect(find.text('40 %'), findsOneWidget);
  });

  testWidgets('n\'affiche plus « Pour vous »', (tester) async {
    await pump(tester);
    expect(find.text('Pour vous'), findsNothing);
    expect(find.textContaining('Sélection du jour'), findsNothing);
  });

  testWidgets('peut différer le branding sans masquer la progression',
      (tester) async {
    await pump(tester, showBranding: false);

    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == 'ORBIT IPTV',
      ),
      findsNothing,
    );
    expect(find.text('40 %'), findsOneWidget);
  });

  testWidgets('affiche les 4 sections d\'abonnement', (tester) async {
    await pump(tester);
    expect(find.text('Chaînes TV'), findsOneWidget);
    expect(find.text('Films & VOD'), findsOneWidget);
    expect(find.text(AppLocalizationsFr().series), findsOneWidget);
    expect(find.text('EPG'), findsOneWidget);
  });

  testWidgets('place le message de chargement sous les icônes de progression',
      (tester) async {
    await pump(tester, currentStep: StartupStep.live);

    final iconsRect = tester.getRect(find.byIcon(Icons.live_tv));
    final messageRect = tester.getRect(
      find.textContaining(AppLocalizationsFr().updatingMediaContent),
    );
    expect(messageRect.top, greaterThan(iconsRect.bottom));
  });

  testWidgets('propose les abonnements si le rafraîchissement est bloqué',
      (tester) async {
    var openedSubscriptions = false;
    await pump(
      tester,
      percent: 0,
      currentStep: StartupStep.live,
      failureMessage: 'Le chargement du direct est inhabituellement long.',
      onOpenSubscriptions: () => openedSubscriptions = true,
    );

    expect(
      find.text('Le chargement du direct est inhabituellement long.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Vérifier l’abonnement'));
    expect(openedSubscriptions, isTrue);
  });

  testWidgets('affiche uniquement les sections de la phase de démarrage',
      (tester) async {
    await pump(
      tester,
      visibleSteps: const [
        StartupStep.radio,
        StartupStep.replay,
        StartupStep.epg,
        StartupStep.ai,
      ],
    );

    expect(find.text('Radios'), findsOneWidget);
    expect(find.text('Replay'), findsOneWidget);
    expect(find.text('EPG'), findsOneWidget);
    expect(find.text('Recommandations'), findsOneWidget);
    expect(find.text('Chaînes TV'), findsNothing);
    expect(find.text('Films & VOD'), findsNothing);
  });

  testWidgets('affiche « Prêt ! » une fois la mise à jour terminée',
      (tester) async {
    await pump(tester, percent: 100, isFinished: true);
    expect(find.text('Prêt !'), findsOneWidget);
    expect(find.textContaining('Mise à jour du contenu'), findsNothing);
  });

  testWidgets('localizes progress and subscription recovery', (tester) async {
    await pump(
      tester,
      locale: const Locale('en'),
      currentStep: StartupStep.live,
      failureMessage: 'Connection unavailable',
      onOpenSubscriptions: () {},
    );
    expect(find.text('Live channels'), findsOneWidget);
    expect(find.text('Check subscription'), findsOneWidget);
  });

  testWidgets('long translated labels fit on a narrow screen', (tester) async {
    await pump(
      tester,
      locale: const Locale('de'),
      size: const Size(360, 800),
      visibleSteps: StartupStep.values,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('paysage : pas d\'overflow, nom et sections visibles',
      (tester) async {
    await pump(
      tester,
      currentStep: StartupStep.live,
      size: const Size(1000, 480),
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == 'ORBIT IPTV',
      ),
      findsOneWidget,
    );
    expect(find.text('Chaînes TV'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('l\'écran de démarrage ne contient plus le carrousel « Pour vous »', () {
    final src = File(
      'lib/features/startup/startup_splash_screen.dart',
    ).readAsStringSync();
    expect(src.contains('Pour vous'), isFalse);
    expect(src.contains('Sélection du jour'), isFalse);
    expect(src.contains('PersonalizedRecommendations'), isFalse);
  });
}
