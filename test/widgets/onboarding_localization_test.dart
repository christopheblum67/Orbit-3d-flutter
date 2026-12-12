import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/navigation/app_router.dart' as app;
import 'package:orbit_3d_flutter/core/navigation/with_back_handling.dart';
import 'package:orbit_3d_flutter/features/onboarding/onboarding_screen.dart';
import 'package:orbit_3d_flutter/core/hardware/hardware_detector.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/storage_service.dart';

class _Storage extends StorageService {
  final settings = <String, dynamic>{};

  @override
  Future<void> setSetting(String key, dynamic value) async {
    settings[key] = value;
  }
}

void main() {
  testWidgets('diagnostics pushed from a caller returns to that caller',
      (tester) async {
    final route = app.router.configuration.routes
        .whereType<GoRoute>()
        .singleWhere((route) => route.path == '/onboarding');
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () => context.push('/onboarding?from=settings'),
            child: const Text('OPEN'),
          ),
        ),
      ),
      route,
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        deviceHardwareDetectionProvider.overrideWithValue(
          () async => const HardwareSpecs(
            deviceName: 'Test',
            brand: 'Test',
            isTv: false,
            isPhysicalDevice: true,
            totalRamMb: 4096,
            lowRam: false,
            sdkInt: 30,
            connection: ConnectionKind.wifi,
            recommendedProfile: DeviceProfile.standard,
          ),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),);
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(find.byType(ModalBackHandling), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('OPEN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('first launch onboarding does not use settings back handling',
      (tester) async {
    final route = app.router.configuration.routes
        .whereType<GoRoute>()
        .singleWhere((route) => route.path == '/onboarding');
    final router = GoRouter(initialLocation: '/onboarding', routes: [route]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),);
    await tester.pump();
    expect(find.byType(OnboardingConfigScreen), findsOneWidget);
    expect(find.byType(ModalBackHandling), findsNothing);
  });

  for (final size in [const Size(960, 540), const Size(360, 720)]) {
    testWidgets('device profiles use available space at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          deviceHardwareDetectionProvider.overrideWithValue(
            () async => const HardwareSpecs(
              deviceName: 'Test',
              brand: 'Test',
              isTv: false,
              isPhysicalDevice: true,
              totalRamMb: 4096,
              lowRam: false,
              sdkInt: 30,
              connection: ConnectionKind.wifi,
              recommendedProfile: DeviceProfile.standard,
            ),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: OnboardingConfigScreen(),
        ),
      ),);
      await tester.pumpAndSettle();
      final l = lookupAppLocalizations(const Locale('en'));
      final device = tester.getRect(find.text(l.onboardingDeviceDetected));
      final options =
          tester.getRect(find.byKey(const ValueKey('device-profile-options')));
      if (size.width >= 600) {
        expect(options.left, greaterThan(device.right));
        expect(find.text(l.onboardingProfile('Standard')).hitTestable(),
            findsOneWidget,);
        expect(find.text(l.onboardingProfile('Ultra')).hitTestable(),
            findsOneWidget,);
      } else {
        expect(options.top, greaterThan(device.bottom));
      }
      for (final profile in ['Standard', 'Ultra']) {
        expect(find.text(l.onboardingProfile(profile)), findsOneWidget);
      }
      expect(find.text(l.confirmAndContinue).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('onboarding uses the selected language', (tester) async {
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: OnboardingConfigScreen(),
      ),
    ),);
    expect(find.text('Welcome to Orbit IPTV'), findsOneWidget);
    expect(find.text('Adjust manually'), findsNothing);
    expect(find.text('Analyzing device…'), findsOneWidget);
  });

  testWidgets('device profile can be selected immediately and saved',
      (tester) async {
    final storage = _Storage();
    final router = GoRouter(initialLocation: '/onboarding', routes: [
      GoRoute(
        path: '/onboarding',
        builder: (_, __) => const OnboardingConfigScreen(),
      ),
      GoRoute(
        path: '/startup',
        builder: (_, __) => const Scaffold(body: Text('Started')),
      ),
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        deviceHardwareDetectionProvider
            .overrideWithValue(() async => const HardwareSpecs(
                  deviceName: 'Test',
                  brand: 'Test',
                  isTv: false,
                  isPhysicalDevice: true,
                  totalRamMb: 4096,
                  lowRam: false,
                  sdkInt: 30,
                  connection: ConnectionKind.wifi,
                  recommendedProfile: DeviceProfile.standard,
                ),),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),);
    await tester.pumpAndSettle();
    final l = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l.onboardingChooseProfile), findsOneWidget);
    expect(find.text(l.onboardingAdjust), findsNothing);
    expect(find.text(l.onboardingProfile('Standard')), findsOneWidget);
    final ultra = find.text(l.onboardingProfile('Ultra'));
    await tester.ensureVisible(ultra);
    await tester.tap(ultra);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.confirmAndContinue));
    await tester.pumpAndSettle();
    expect(storage.settings['device_profile'], 'ultra');
    expect(storage.settings['onboarding_done'], isTrue);
    expect(find.text('Started'), findsOneWidget);
  });
}
