import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/features/radio/radio_screen.dart';
import 'package:orbit_3d_flutter/features/radio/widgets/radio_station_card.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/radio_favorites_provider.dart';
import 'package:orbit_3d_flutter/services/radio_service.dart';

class _FakeRadio extends ChangeNotifier implements RadioService {
  bool _playing = false;
  String? played;

  @override
  bool get isPlaying => _playing;

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  Future<void> play(String url) async {
    played = url;
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    _playing = false;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Favorites extends RadioFavoritesNotifier {
  @override
  Set<String> build() => const {'B'};

  @override
  Future<void> toggle(String stationName) async {
    state = state.contains(stationName)
        ? ({...state}..remove(stationName))
        : {...state, stationName};
  }
}

Channel _station(String name) => Channel(
      id: name,
      name: name,
      logoUrl: '',
      streamUrl: 'https://example.test/$name.mp3',
      group: 'Pop',
    );

Future<_FakeRadio> _pump(WidgetTester tester, {Size? size}) async {
  tester.view.physicalSize = size ?? const Size(1000, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final radio = _FakeRadio();
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, __) => const RadioScreen())],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        radioChannelsProvider.overrideWith(
          (ref) async => [for (final n in 'ABCDEFGH'.split('')) _station(n)],
        ),
        radioServiceProvider.overrideWith((ref) => radio),
        radioFavoritesProvider.overrideWith(_Favorites.new),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return radio;
}

void main() {
  testWidgets('stations are shown in a multi-column grid', (tester) async {
    await _pump(tester);
    final cards = find.byType(RadioStationCard);
    expect(cards, findsWidgets);
    final first = tester.getTopLeft(cards.at(0));
    final second = tester.getTopLeft(cards.at(1));
    expect(second.dy, first.dy);
    expect(second.dx, greaterThan(first.dx));
  });

  testWidgets('phone width keeps two columns without overflow', (tester) async {
    await _pump(tester, size: const Size(390, 844));
    final cards = find.byType(RadioStationCard);
    expect(
      tester.getTopLeft(cards.at(1)).dy,
      tester.getTopLeft(cards.at(0)).dy,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('round buttons play, stop and favorite a station',
      (tester) async {
    final radio = await _pump(tester);
    final card = find.byType(RadioStationCard).first;

    await tester.tap(
      find.descendant(of: card, matching: find.byIcon(Icons.play_arrow_rounded)),
    );
    await tester.pumpAndSettle();
    expect(radio.played, 'https://example.test/A.mp3');
    expect(
      find.descendant(of: card, matching: find.byIcon(Icons.stop_rounded)),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: card, matching: find.byIcon(Icons.stop_rounded)),
    );
    await tester.pumpAndSettle();
    expect(radio.isPlaying, isFalse);

    final heart = find.descendant(
      of: card,
      matching: find.byIcon(Icons.favorite_border_rounded),
    );
    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: card, matching: find.byIcon(Icons.favorite_rounded)),
      findsOneWidget,
    );
  });

  testWidgets('D-pad walks the grid card by card; OK plays', (tester) async {
    final radio = await _pump(tester);
    final cards = find.byType(RadioStationCard);
    Rect focused() => FocusManager.instance.primaryFocus!.rect;

    expect(focused().topLeft, tester.getTopLeft(cards.at(0)));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focused().topLeft, tester.getTopLeft(cards.at(1)));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused().top, greaterThan(tester.getTopLeft(cards.at(1)).dy));

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(radio.played, isNotNull);
    expect(radio.isPlaying, isTrue);
  });
}
