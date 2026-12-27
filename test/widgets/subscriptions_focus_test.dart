import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/features/subscriptions/subscriptions_screen.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';

Subscription _sub(String id, {bool active = false}) => Subscription(
      id: id,
      name: 'Abo $id',
      type: SubscriptionType.xtream,
      baseUrl: 'https://panel.example',
      username: 'user',
      password: 'pass',
      createdAt: DateTime(2026),
    )..isActive = active;

class _Subscriptions extends SubscriptionsNotifier {
  @override
  List<Subscription> build() => [_sub('a'), _sub('b', active: true)];
}

class _Testing extends SubscriptionsTestingNotifier {
  @override
  Set<String> build() => const {};
}

/// Icônes sous le widget qui a le focus : identifie le bouton focalisé.
List<IconData> _focusedIcons() {
  final context = FocusManager.instance.primaryFocus?.context;
  final icons = <IconData>[];
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Icon && widget.icon != null) icons.add(widget.icon!);
    element.visitChildren(visit);
  }

  (context as Element?)?.visitChildren(visit);
  return icons;
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('abonnements : fonds pleins et D-pad sur l\'abonnement actif',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final tv = TvModeNotifier()..enable();
    addTearDown(tv.dispose);
    final active = _sub('b', active: true);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const SubscriptionsScreen()),
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tvModeNotifierProvider.overrideWithValue(tv),
        subscriptionsProvider.overrideWith(_Subscriptions.new),
        subscriptionsTestingProvider.overrideWith(_Testing.new),
        activeSubscriptionProvider.overrideWithValue(active),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),);
    await tester.pumpAndSettle();

    // Les cartes et leurs pastilles ont un fond opaque.
    for (final id in ['a', 'b']) {
      final circle = find.byKey(ValueKey<String>('subscription-circle-$id'));
      final decorations = <BoxDecoration>[
        for (final element in find
            .ancestor(of: circle, matching: find.byType(Container))
            .evaluate())
          if ((element.widget as Container).decoration is BoxDecoration)
            (element.widget as Container).decoration! as BoxDecoration,
        (tester.widget<Container>(circle).decoration! as BoxDecoration),
      ];
      expect(decorations.length, greaterThanOrEqualTo(2));
      for (final decoration in decorations) {
        if (decoration.color != null) expect(decoration.color!.a, 1.0);
      }
    }

    // Focus initial : la pastille de l'abonnement actif (le 2e).
    final circleB = find.byKey(const ValueKey<String>('subscription-circle-b'));
    expect(_focusedIcons(), contains(Icons.dns_rounded));
    expect(
      FocusManager.instance.primaryFocus!.rect.contains(
        tester.getCenter(circleB),
      ),
      isTrue,
    );

    // À droite de la pastille : le bouton aligné (modifier), puis test en haut
    // et supprimer en bas.
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focusedIcons(), contains(Icons.edit));
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(_focusedIcons(), contains(Icons.wifi_find));
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedIcons(), contains(Icons.delete));
  });
}
