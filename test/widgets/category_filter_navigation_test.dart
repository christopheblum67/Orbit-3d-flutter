import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/features/settings/category_filter_screen.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';

class _Filters extends VodCategoryFilterNotifier {
  static final toggled = <String>[];

  @override
  VodCategoryFilter build() => const VodCategoryFilter(subscriptionId: 'sub');

  @override
  Future<bool> rescan({ApiService? api, bool force = false}) async => true;

  @override
  Future<void> setVodCategoryVisible(String categoryId, bool visible) async {
    toggled.add('$categoryId:$visible');
  }
}

void main() {
  testWidgets('embedded tabs respond after navigating down from the header',
      (tester) async {
    final subscription = Subscription(
      id: 'sub',
      name: 'Test',
      type: SubscriptionType.m3u,
      createdAt: DateTime(2020),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeSubscriptionProvider.overrideWithValue(subscription),
          vodCategoryFilterProvider.overrideWith(_Filters.new),
          vodCategoriesProvider.overrideWith((ref) async =>
              const [MediaCategory(id: 'films', name: 'Action')],),
          seriesCategoriesProvider.overrideWith((ref) async => []),
          liveChannelsAllProvider.overrideWith((ref) async => []),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CategoryFilterScreen(embedded: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.byIcon(Icons.refresh_rounded))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Category tab 2');
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Category tab 1');
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Category tab 0');
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Category tab 1');
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
  });

  testWidgets('category tabs follow D-pad left and right', (tester) async {
    final subscription = Subscription(
      id: 'sub',
      name: 'Test',
      type: SubscriptionType.m3u,
      createdAt: DateTime(2020),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const CategoryFilterScreen()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeSubscriptionProvider.overrideWithValue(subscription),
          vodCategoryFilterProvider.overrideWith(_Filters.new),
          vodCategoriesProvider.overrideWith((ref) async =>
              const [MediaCategory(id: 'films', name: 'Action')],),
          seriesCategoriesProvider.overrideWith((ref) async => []),
          liveChannelsAllProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Categories'), findsOneWidget);
    expect(find.text('Rescan categories'), findsOneWidget);
    expect(find.text('Settings for this subscription — Never scanned'),
        findsOneWidget,);
    final focus = tester.widget<Focus>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Focus && widget.focusNode?.debugLabel == 'Category tab 0',
      ),
    );
    focus.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Category tab 1');
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Category tab 2');
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Category tab 1');
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    // Bas depuis l'onglet Films : première tuile de la grille.
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Category first tile 1',);
  });

  group('grille multi-colonnes', () {
    Future<void> pumpGrid(WidgetTester tester) async {
      final subscription = Subscription(
        id: 'sub',
        name: 'Test',
        type: SubscriptionType.m3u,
        createdAt: DateTime(2020),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeSubscriptionProvider.overrideWithValue(subscription),
            vodCategoryFilterProvider.overrideWith(_Filters.new),
            vodCategoriesProvider.overrideWith((ref) async => [
                  for (var i = 0; i < 7; i++)
                    MediaCategory(id: 'c$i', name: 'Cat $i', count: i + 1),
                ],),
            seriesCategoriesProvider.overrideWith((ref) async => const [
                  MediaCategory(id: 's0', name: 'Serie 0'),
                  MediaCategory(id: 's1', name: 'Serie 1'),
                ],),
            liveChannelsAllProvider.overrideWith((ref) async => []),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CategoryFilterScreen(embedded: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Onglet Films.
      await tester.tap(find.descendant(
        of: find.byType(TabBar),
        matching: find.text('Movies'),
      ),);
      await tester.pumpAndSettle();
    }

    Offset tile(WidgetTester tester, String id) =>
        tester.getTopLeft(find.byKey(ValueKey(id)));

    Offset focused() => FocusManager.instance.primaryFocus!.rect.topLeft;

    /// Focus sur la cible de la tuile : le `Focus` au-dessus de `ExcludeFocus`.
    Future<void> focusTile(WidgetTester tester, String id) async {
      final inner = find.descendant(
        of: find.byKey(ValueKey(id)),
        matching: find.byType(ExcludeFocus),
      );
      Focus.of(tester.element(inner.first)).requestFocus();
      await tester.pumpAndSettle();
    }

    /// Avance image par image : le glissement entre onglets a besoin d'images
    /// pour se terminer, et le focus attend la fin du glissement.
    Future<void> settleFocusTimers(WidgetTester tester) async {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('les catégories sont rangées sur plusieurs colonnes',
        (tester) async {
      await pumpGrid(tester);
      expect(find.byType(SliverGrid), findsOneWidget);
      // 800 px de large : trois colonnes.
      expect(tile(tester, 'c0').dy, tile(tester, 'c1').dy);
      expect(tile(tester, 'c1').dy, tile(tester, 'c2').dy);
      expect(tile(tester, 'c3').dx, tile(tester, 'c0').dx);
      expect(tile(tester, 'c3').dy, greaterThan(tile(tester, 'c0').dy));
      expect(tile(tester, 'c1').dx, greaterThan(tile(tester, 'c0').dx));
    });

    testWidgets('le D-pad parcourt la grille puis change d\'onglet au bord',
        (tester) async {
      await pumpGrid(tester);
      final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
      expect(tabs.index, 1);

      FocusManager.instance.primaryFocus?.unfocus();
      await focusTile(tester, 'c0');
      // Le focus se pose sur la tuile elle-même (une seule cible par tuile).
      expect(focused(), tile(tester, 'c0'));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(focused(), tile(tester, 'c1'));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(focused(), tile(tester, 'c4'));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(focused(), tile(tester, 'c1'));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(focused(), tile(tester, 'c2'));
      expect(tabs.index, 1);

      // Bord droit : onglet Séries, focus sur sa première catégorie.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Category tab 2');
      await settleFocusTimers(tester);
      expect(tabs.index, 2);
      expect(FocusManager.instance.primaryFocus?.debugLabel,
          'Category first tile 2',);

      // Bord gauche : retour sur Films.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settleFocusTimers(tester);
      expect(tabs.index, 1);
      expect(FocusManager.instance.primaryFocus?.debugLabel,
          'Category first tile 1',);

      // Haut depuis la première ligne : retour à la barre d'onglets.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        startsWith('Category tab'),
      );
    });

    testWidgets('OK bascule la catégorie sous le focus', (tester) async {
      _Filters.toggled.clear();
      await pumpGrid(tester);
      await focusTile(tester, 'c1');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      // Visible → masquée : la case cochée devient décochée.
      expect(_Filters.toggled, ['c1:false']);
    });
  });
}
