import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/navigation/route_meta.dart';
import 'package:orbit_3d_flutter/core/navigation/with_back_handling.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/features/replay/replay_screen.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/models/replay_item.dart';
import 'package:orbit_3d_flutter/models/user_preferences.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/preferences_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/recently_watched_provider.dart';

/// Textes sous le widget qui a le focus (étiquette de la tuile focalisée).
String _focusedText() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return '';
  final texts = <String>[];
  void visit(Element element) {
    final widget = element.widget;
    if (widget is RichText) texts.add(widget.text.toPlainText());
    element.visitChildren(visit);
  }

  (context as Element).visitChildren(visit);
  return texts.join('|');
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump(const Duration(milliseconds: 100));
}

Future<GoRouter> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final today = DateTime.now();
  final channels = [
    for (var i = 0; i < 6; i++)
      Channel(
        id: 'fr$i',
        name: 'Chaine FR $i',
        group: 'FR',
        logoUrl: '',
        streamUrl: '',
        supportsReplay: true,
      ),
    for (var i = 0; i < 3; i++)
      Channel(
        id: 'be$i',
        name: 'Chaine BE $i',
        group: 'BE',
        logoUrl: '',
        streamUrl: '',
        supportsReplay: true,
      ),
  ];
  final items = [
    for (var day = 0; day < 2; day++)
      for (var i = 0; i < 4; i++)
        ReplayItem(
          id: '$day-$i',
          title: 'Programme $day-$i',
          streamUrl: '',
          startTime: '',
          endTime: '',
          startAt: DateTime(today.year, today.month, today.day - day, 8 + i),
          endAt: DateTime(today.year, today.month, today.day - day, 9 + i),
        ),
  ];
  final tv = TvModeNotifier()..enable();
  addTearDown(tv.dispose);
  final router = GoRouter(initialLocation: '/home', routes: [
    GoRoute(path: '/home', builder: (_, __) => const Text('Accueil')),
    GoRoute(
      path: '/replay',
      pageBuilder: (context, state) => const MaterialPage(
        child: WithBackHandling(
          meta: RouteMeta.custom(handleReplayBack),
          child: ReplayScreen(),
        ),
      ),
    ),
    GoRoute(path: '/player', builder: (_, __) => const Text('Lecteur')),
  ],);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      tvModeNotifierProvider.overrideWithValue(tv),
      liveChannelsProvider.overrideWith((ref) async => channels),
      favoritesProvider.overrideWithBuild((ref, notifier) => {}),
      recentlyWatchedProvider.overrideWithBuild((ref, notifier) => {}),
      preferencesProvider
          .overrideWithBuild((ref, notifier) => const UserPreferences()),
      channelReplaysProvider.overrideWith((ref, id) async => items),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: const Locale('fr'),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ),);
  await tester.pumpAndSettle();
  unawaited(router.push('/replay'));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('arrivée : le focus est sur le rail, pas sur la première chaîne',
      (tester) async {
    await _open(tester);

    expect(_focusedText(), contains('Tous'));
    expect(_focusedText(), isNot(contains('Chaine')));
  });

  testWidgets('une chaîne ouverte : focus sur le jour, puis les programmes',
      (tester) async {
    await _open(tester);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focusedText(), contains('Chaine FR 0'));
    await _press(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.text('Programme 0-0'), findsOneWidget);
    expect(_focusedText(), "Aujourd'hui");

    // Une ligne = un arrêt de focus : un appui par programme.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedText(), contains('Programme 0-0'));
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedText(), contains('Programme 0-1'));
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedText(), contains('Programme 0-2'));
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(_focusedText(), contains('Programme 0-1'));
  });

  testWidgets(
      'retour système : la grille revient, même catégorie, focus sur la chaîne',
      (tester) async {
    await _open(tester);
    // Catégorie « BE » : on la choisit au rail, puis on ouvre la 2e chaîne.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedText(), contains('BE'));
    await _press(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Chaine FR 0'), findsNothing);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focusedText(), contains('Chaine BE 1'));
    await _press(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Programme 0-0'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Accueil'), findsNothing);
    expect(find.text('Programme 0-0'), findsNothing);
    expect(find.text('Chaine FR 0'), findsNothing);
    expect(find.text('Chaine BE 1'), findsOneWidget);
    expect(_focusedText(), contains('Chaine BE 1'));
  });
}
