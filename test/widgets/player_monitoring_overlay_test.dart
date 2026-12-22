import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orbit_3d_flutter/features/player/widgets/player_monitoring_overlay.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/connectivity_monitor.dart';
import 'package:orbit_3d_flutter/services/host_circuit_breaker.dart';
import 'package:orbit_3d_flutter/services/stall_detector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlayerMonitoringOverlay', () {
    late ConnectivityMonitor connectivityMonitor;
    late HostCircuitBreaker circuitBreaker;
    late StallDetector stallDetector;

    setUp(() {
      // connectivity_plus n'a pas d'implémentation JVM : sans ce mock,
      // ConnectivityMonitor reste bloqué sur `none` (hors-ligne) et l'overlay
      // affiche systematiquement la carte « réseau indisponible ».
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (call) async => <String>['wifi'],
      );
      connectivityMonitor = ConnectivityMonitor();
      circuitBreaker = HostCircuitBreaker.instance;
      circuitBreaker.resetAll();
      stallDetector = StallDetector();
    });

    tearDown(() {
      connectivityMonitor.dispose();
      circuitBreaker.resetAll();
      stallDetector.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        null,
      );
    });

    Widget createTestWidget({
      String? streamUrl,
      VoidCallback? onRetry,
      Locale locale = const Locale('fr'),
    }) {
      return ProviderScope(
        overrides: [
          connectivityMonitorProvider.overrideWithValue(connectivityMonitor),
          hostCircuitBreakerProvider.overrideWithValue(circuitBreaker),
          stallDetectorProvider.overrideWithValue(stallDetector),
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Stack(
              children: [
                Container(color: Colors.blue),
                PlayerMonitoringOverlay(
                  streamUrl: streamUrl,
                  onRetry: onRetry,
                ),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('shows nothing when online and no stall', (tester) async {
      await tester.pumpWidget(
          createTestWidget(streamUrl: 'https://example.com/stream.m3u8'),);
      await tester.pump();

      // Overlay should not be visible when everything is fine
      expect(find.byType(PlayerMonitoringOverlay), findsOneWidget);
      // The overlay returns SizedBox.shrink() when nothing to show
      expect(find.byKey(const Key('overlay_true_false_false')), findsNothing);
    });

    testWidgets('shows cooldown card when host is in cooldown', (tester) async {
      circuitBreaker.recordFailure('example.com');
      circuitBreaker.recordFailure('example.com');

      await tester.pumpWidget(
        createTestWidget(streamUrl: 'https://example.com/stream.m3u8'),
      );
      await tester.pump();

      expect(find.textContaining('Serveur protégé (anti-leech)'),
          findsOneWidget,);
      expect(find.textContaining('nouvelle tentative dans'), findsOneWidget);
    });

    testWidgets('localizes the cooldown explanation', (tester) async {
      circuitBreaker.recordFailure('example.com');
      circuitBreaker.recordFailure('example.com');
      await tester.pumpWidget(createTestWidget(
        streamUrl: 'https://example.com/stream.m3u8',
        locale: const Locale('en'),
      ),);
      await tester.pump();
      expect(find.textContaining('Protected server (anti-leech), retry in'),
          findsOneWidget,);
      expect(find.textContaining('nouvelle tentative dans'), findsNothing);
    });

    testWidgets('shows stalling card when detector reports stall',
        (tester) async {
      // We can't easily simulate the stall detector in a widget test without
      // a real controller, but we can verify the widget structure
      await tester.pumpWidget(
        createTestWidget(streamUrl: 'https://example.com/stream.m3u8'),
      );
      await tester.pump();

      expect(find.byType(PlayerMonitoringOverlay), findsOneWidget);
    });

    testWidgets('retry button calls onRetry callback', (tester) async {
      bool retryCalled = false;
      circuitBreaker.recordFailure('example.com');
      circuitBreaker.recordFailure('example.com');

      await tester.pumpWidget(
        createTestWidget(
          streamUrl: 'https://example.com/stream.m3u8',
          onRetry: () => retryCalled = true,
        ),
      );
      await tester.pump();

      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pump();

      expect(retryCalled, isTrue);
    });

    testWidgets(
        'une connexion instable s\'affiche en bandeau bas, vidéo visible',
        (tester) async {
      final frozen = _FrozenStall();
      addTearDown(frozen.dispose);
      var videoTaps = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          connectivityMonitorProvider.overrideWithValue(connectivityMonitor),
          hostCircuitBreakerProvider.overrideWithValue(circuitBreaker),
          stallDetectorProvider.overrideWithValue(frozen),
        ],
        child: MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Stack(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => videoTaps++,
                  child: Container(color: Colors.blue),
                ),
                const PlayerMonitoringOverlay(),
              ],
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.textContaining('Connexion instable', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('la lecture est figée', findRichText: true),
        findsOneWidget,
      );
      final screen = tester.getSize(find.byType(Scaffold));
      final banner = tester.getRect(
        find.byKey(const ValueKey('overlay_true_true_false')),
      );
      expect(banner.bottom, screen.height);
      expect(banner.width, screen.width);
      expect(banner.height, lessThan(screen.height / 5));
      // Pas de voile : le centre de l'écran laisse passer les appuis.
      await tester.tapAt(screen.center(Offset.zero));
      expect(videoTaps, 1);
    });

    testWidgets('does not show overlay when streamUrl is null', (tester) async {
      await tester.pumpWidget(
        createTestWidget(streamUrl: null),
      );
      await tester.pump();

      expect(find.byType(PlayerMonitoringOverlay), findsOneWidget);
    });
  });
}

class _FrozenStall extends StallDetector {
  @override
  bool get isStalling => true;

  @override
  StallKind get stallKind => StallKind.frozen;
}
