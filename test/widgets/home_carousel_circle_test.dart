import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/theme/app_theme.dart';
import 'package:orbit_3d_flutter/core/services/refresh_steps_controller.dart'
    show StartupStep;
import 'package:orbit_3d_flutter/core/widgets/home_clock.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/features/home/home_screen.dart';
import 'package:orbit_3d_flutter/features/home_shell.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';

void main() {
  setUpAll(() => HomeScreen.posterWarmupDelay = null);
  testWidgets('home follows light and dark themes without losing contrast',
      (tester) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
    ],);
    addTearDown(router.dispose);

    Widget home(ThemeMode mode) => ProviderScope(
          overrides: [
            sourceTypeProvider.overrideWith((ref) async => 'xtream'),
            currentProfileProvider.overrideWithBuild((ref, notifier) => null),
            activeSubscriptionProvider.overrideWith((ref) => null),
            favoritesProvider.overrideWithBuild((ref, notifier) => {}),
            lastRefreshTimestampProvider.overrideWithBuild(
              (ref, notifier) => DateTime.now(),
            ),
          ],
          child: MaterialApp.router(
            locale: const Locale('fr'),
            theme: AppTheme.lightTheme(),
            darkTheme: AppTheme.darkTheme(),
            themeMode: mode,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        );

    await tester.pumpWidget(home(ThemeMode.dark));
    await tester.pumpAndSettle();
    Scaffold scaffold() => tester.widget<Scaffold>(find
        .descendant(
          of: find.byType(HomeScreen),
          matching: find.byType(Scaffold),
        )
        .first,);
    expect(scaffold().backgroundColor, const Color(0xFF0E1117));

    await tester.pumpWidget(home(ThemeMode.light));
    await tester.pumpAndSettle();
    expect(scaffold().backgroundColor,
        AppTheme.lightTheme().scaffoldBackgroundColor,);
    final title = tester.widget<Text>(find.text('Chaînes TV').first);
    expect(title.style!.color, AppTheme.lightTheme().colorScheme.onSurface);
    final profile = tester.widget<Text>(find.text('Profil').first);
    expect(profile.style!.color, AppTheme.lightTheme().colorScheme.onSurface);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(960, 540), const Size(390, 844)]) {
    for (final tvEnabled in [false, true]) {
      testWidgets('home shortcuts remain reachable: $size TV=$tvEnabled',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final tvMode = TvModeNotifier();
        if (tvEnabled) tvMode.enable();
        addTearDown(tvMode.dispose);
        final profile = UserProfile(
          id: 'profile',
          firstName: 'Christophe',
          dateOfBirth: DateTime(1990),
          gender: '',
          favoriteGenres: const [],
        );
        final subscription = tvEnabled
            ? Subscription(
                id: 'subscription',
                name: 'Subscription',
                type: SubscriptionType.xtream,
                createdAt: DateTime(2020),
                validUntil: DateTime.now().add(const Duration(days: 10)),
              )
            : null;
        final router = GoRouter(initialLocation: '/home', routes: [
          ShellRoute(
            builder: (_, __, child) => HomeShell(child: child),
            routes: [
              GoRoute(
                path: '/home',
                builder: (_, __) => const HomeScreen(),
              ),
              GoRoute(
                path: '/settings',
                builder: (_, __) =>
                    const Scaffold(body: Text('Settings opened')),
              ),
              GoRoute(
                path: '/subscriptions',
                builder: (_, __) =>
                    const Scaffold(body: Text('Subscriptions opened')),
              ),
            ],
          ),
          GoRoute(
            path: '/profiles',
            builder: (_, __) => const Scaffold(body: Text('Profile opened')),
          ),
        ],);
        addTearDown(router.dispose);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            tvModeNotifierProvider.overrideWithValue(tvMode),
            sourceTypeProvider.overrideWith((ref) async => 'xtream'),
            currentProfileProvider
                .overrideWithBuild((ref, notifier) => profile),
            activeSubscriptionProvider.overrideWith((ref) => subscription),
            favoritesProvider.overrideWithBuild((ref, notifier) => {}),
            lastRefreshTimestampProvider.overrideWithBuild(
              (ref, notifier) => DateTime.now(),
            ),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),);
        await tester.pumpAndSettle();

        Future<void> key(LogicalKeyboardKey key) async {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
        }

        bool focused(Finder finder) =>
            Focus.of(tester.element(finder)).hasPrimaryFocus;
        final profileLabel = find.text('Christophe');
        final settings = find.descendant(
          of: find.byType(HomeScreen),
          matching: find.byTooltip('Settings'),
        );
        final update = find.descendant(
          of: find.byType(HomeScreen),
          matching: find.byTooltip('Update all data'),
        );
        final status = find.text(
          subscription == null ? 'No subscription' : 'Subscription',
        );
        final clock = find.byType(HomeClock);
        expect(clock, findsOneWidget);
        expect(tester.getTopLeft(clock).dx, 16);
        expect(tester.getTopLeft(clock).dy, greaterThan(size.height / 2));
        expect(tester.getTopLeft(clock).dx,
            lessThan(tester.getTopLeft(status).dx),);
        expect(find.text('Manage subscription'), findsNothing);
        expect(find.text('Gestion Abonnement'), findsNothing);
        if (subscription != null) {
          expect(
            find.text('${subscription.daysUntilExpiry} days left'),
            findsOneWidget,
          );
        }

        await key(LogicalKeyboardKey.arrowDown);
        expect(focused(profileLabel), isTrue,
            reason: 'Actual focus: ${FocusManager.instance.primaryFocus}',);
        expect(tvMode.enabled, isTrue);
        final profileFocus = find.ancestor(
          of: profileLabel,
          matching: find.byType(TvFocus),
        );
        final highlighted = find.descendant(
          of: profileFocus,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is AnimatedContainer &&
                widget.decoration is BoxDecoration &&
                ((widget.decoration! as BoxDecoration).boxShadow?.isNotEmpty ??
                    false),
          ),
        );
        expect(highlighted, findsOneWidget);
        await key(LogicalKeyboardKey.arrowDown);
        expect(focused(profileLabel), isTrue);
        await key(LogicalKeyboardKey.arrowRight);
        expect(focused(settings), isTrue);
        await key(LogicalKeyboardKey.arrowRight);
        expect(focused(settings), isTrue);
        await key(LogicalKeyboardKey.arrowLeft);
        expect(focused(profileLabel), isTrue);
        await key(LogicalKeyboardKey.arrowLeft);
        expect(focused(update), isTrue);
        await key(LogicalKeyboardKey.arrowLeft);
        expect(FocusManager.instance.primaryFocus?.debugLabel,
            'Home subscription',);
        expect(focused(status), isTrue);
        await key(LogicalKeyboardKey.select);
        expect(find.text('Subscriptions opened'), findsOneWidget);
        router.go('/home');
        await tester.pumpAndSettle();
        await tester.ensureVisible(status);
        await tester.pumpAndSettle();
        await tester.tap(status);
        await tester.pumpAndSettle();
        expect(find.text('Subscriptions opened'), findsOneWidget);
        router.go('/home');
        await tester.pumpAndSettle();
        await key(LogicalKeyboardKey.arrowDown);
        await key(LogicalKeyboardKey.arrowLeft);
        await key(LogicalKeyboardKey.arrowLeft);
        expect(focused(status), isTrue);
        await key(LogicalKeyboardKey.arrowRight);
        expect(focused(update), isTrue);
        await key(LogicalKeyboardKey.arrowRight);
        expect(focused(profileLabel), isTrue);
        await key(LogicalKeyboardKey.select);
        expect(find.text('Profile opened'), findsOneWidget);

        router.go('/home');
        await tester.pumpAndSettle();
        await key(LogicalKeyboardKey.arrowDown);
        expect(focused(profileLabel), isTrue);
        await key(LogicalKeyboardKey.arrowRight);
        await key(LogicalKeyboardKey.select);
        expect(find.text('Settings opened'), findsOneWidget);
        router.go('/home');
        await tester.pumpAndSettle();
        await key(LogicalKeyboardKey.arrowDown);
        await key(LogicalKeyboardKey.arrowUp);
        expect(
          tester
              .widget<TvFocus>(find.byKey(const ValueKey('/live')))
              .focusNode!
              .hasPrimaryFocus,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('M3U home carousel exposes the VOD and series tiles',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
    ],);
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sourceTypeProvider.overrideWith((ref) async => 'm3u'),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        activeSubscriptionProvider.overrideWith((ref) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        lastRefreshTimestampProvider.overrideWithBuild(
          (ref, notifier) => DateTime.now(),
        ),
      ],
      child: MaterialApp.router(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.pumpAndSettle();

    final profile = tester.getRect(find.byIcon(Icons.person_outline));
    final settings = tester.getRect(find.byIcon(Icons.settings_outlined));
    expect(settings.right, greaterThan(900));
    expect(profile.left, lessThan(settings.left));
    expect(settings.bottom, greaterThan(500));

    expect(find.byKey(const ValueKey('/vod')), findsOneWidget);
    tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(2);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('/series')), findsOneWidget);
  });

  testWidgets('Multi TV tile follows the active profile setting',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
    ],);
    addTearDown(router.dispose);
    final container = ProviderContainer(overrides: [
      sourceTypeProvider.overrideWith((ref) async => 'xtream'),
      activeSubscriptionProvider.overrideWith((ref) => null),
      favoritesProvider.overrideWithBuild((ref, notifier) => {}),
      lastRefreshTimestampProvider.overrideWithBuild(
        (ref, notifier) => DateTime.now(),
      ),
    ],);
    addTearDown(container.dispose);
    final profile = UserProfile(
      id: 'a',
      firstName: 'A',
      dateOfBirth: DateTime(1990),
      gender: '',
      favoriteGenres: const [],
      settings: const {'multiTvEnabled': false},
    );
    container.read(currentProfileProvider.notifier).setUserProfile(profile);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.pumpAndSettle();
    var page = tester.widget<PageView>(find.byType(PageView));
    expect(page.childrenDelegate.estimatedChildCount, 8);
    page.controller!.jumpToPage(7);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('/radio')), findsOneWidget);
    expect(find.byKey(const ValueKey('/multivideo')), findsNothing);

    container.read(currentProfileProvider.notifier).setUserProfile(
          profile.copyWith(settings: const {'multiTvEnabled': true}),
        );
    await tester.pumpAndSettle();
    page = tester.widget<PageView>(find.byType(PageView));
    expect(page.childrenDelegate.estimatedChildCount, 9);
    page.controller!.jumpToPage(7);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('/multivideo')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'phone portrait enlarges circles and preserves selection on rotation',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
      GoRoute(path: '/vod', builder: (_, __) => const Text('VOD ouverte')),
    ],);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sourceTypeProvider.overrideWith((ref) async => 'xtream'),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        activeSubscriptionProvider.overrideWith((ref) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        lastRefreshTimestampProvider.overrideWithBuild(
          (ref, notifier) => DateTime.now(),
        ),
      ],
      child: MaterialApp.router(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.pumpAndSettle();
    final circle = find.descendant(
      of: find.byKey(const ValueKey('/live')),
      matching: find.byWidgetPredicate((widget) =>
          widget is AnimatedContainer &&
          widget.decoration is BoxDecoration &&
          (widget.decoration! as BoxDecoration).shape == BoxShape.circle,),
    );
    expect(tester.getSize(circle).width, closeTo(390 * 0.68, 0.1));

    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page,
        closeTo(1, 0.01),);

    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    final controller =
        tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(controller.viewportFraction, 0.38);
    expect(controller.page, closeTo(1, 0.01));
    await tester.tap(find.text('Movies'));
    await tester.pumpAndSettle();
    expect(find.text('VOD ouverte'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('last refresh age follows the saved timestamp', (tester) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
    ],);
    addTearDown(router.dispose);
    final container = ProviderContainer(overrides: [
      sourceTypeProvider.overrideWith((ref) async => 'xtream'),
      currentProfileProvider.overrideWithBuild((ref, notifier) => null),
      activeSubscriptionProvider.overrideWith((ref) => null),
      favoritesProvider.overrideWithBuild((ref, notifier) => {}),
      lastRefreshTimestampProvider.overrideWithBuild(
        (ref, notifier) => DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    ],);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.pumpAndSettle();
    expect(find.text('Updated 5 min ago'), findsOneWidget);
    container.read(lastRefreshTimestampProvider.notifier).setTimestamp(null);
    await tester.pump();
    expect(find.text('Last update unknown'), findsOneWidget);
  });

  testWidgets('warns when no update has refreshed the data for over 24 h',
      (tester) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
    ],);
    addTearDown(router.dispose);
    final container = ProviderContainer(overrides: [
      sourceTypeProvider.overrideWith((ref) async => 'xtream'),
      currentProfileProvider.overrideWithBuild((ref, notifier) => null),
      activeSubscriptionProvider.overrideWith((ref) => null),
      favoritesProvider.overrideWithBuild((ref, notifier) => {}),
      lastRefreshTimestampProvider.overrideWithBuild(
        (ref, notifier) => DateTime.now().subtract(const Duration(hours: 30)),
      ),
      // Pas de mise à jour automatique : on observe seulement l'alerte.
      silentRefreshRetryProvider.overrideWithBuild(
        (ref, notifier) => DateTime.now().add(const Duration(hours: 1)),
      ),
    ],);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.pumpAndSettle();
    expect(find.textContaining('Data not refreshed for 30 h'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

    container
        .read(refreshStatusProvider.notifier)
        .finished({StartupStep.series});
    await tester.pump();
    expect(find.textContaining('Update incomplete'), findsOneWidget);

    container.read(refreshStatusProvider.notifier).started();
    await tester.pump();
    expect(find.text('Updating…'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
  });

  testWidgets('carousel circles navigate with the remote', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
      GoRoute(path: '/vod', builder: (_, __) => const Text('VOD ouverte')),
    ],);
    addTearDown(router.dispose);
    final tvMode = TvModeNotifier()..enable();
    addTearDown(tvMode.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tvModeNotifierProvider.overrideWith((ref) => tvMode),
        sourceTypeProvider.overrideWith((ref) async => 'xtream'),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        activeSubscriptionProvider.overrideWith((ref) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        lastRefreshTimestampProvider.overrideWithBuild(
          (ref, notifier) => DateTime.now(),
        ),
      ],
      child: MaterialApp.router(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.pumpAndSettle();
    Finder circleFor(String route) => find.descendant(
          of: find.byKey(ValueKey(route)),
          matching: find.byWidgetPredicate((widget) =>
              widget is AnimatedContainer &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).shape == BoxShape.circle,),
        );
    BoxDecoration circleDecoration(String route) =>
        tester.widget<AnimatedContainer>(circleFor(route)).decoration!
            as BoxDecoration;

    final liveIcon = find.descendant(
      of: find.byKey(const ValueKey('/live')),
      matching: find.byIcon(Icons.tv_rounded),
    );
    expect(tester.getCenter(liveIcon).dx,
        closeTo(tester.getCenter(circleFor('/live')).dx, 1),);
    expect(
      find.byWidgetPredicate((widget) =>
          widget is AnimatedContainer &&
          widget.decoration is BoxDecoration &&
          (widget.decoration! as BoxDecoration).shape == BoxShape.circle,),
      findsWidgets,
    );
    expect(circleDecoration('/live').boxShadow, isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('/vod'));
    expect(tester.widget<TvFocus>(tile).enableTvEffects, isFalse);
    final decoration = circleDecoration('/vod');
    expect(circleDecoration('/live').boxShadow, isEmpty);
    expect(decoration.boxShadow, isNotEmpty);
    final node = tester.widget<TvFocus>(tile).focusNode!;
    node.unfocus();
    await tester.pumpAndSettle();
    expect(circleDecoration('/vod').boxShadow, isEmpty);
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(circleDecoration('/vod').boxShadow, isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('VOD ouverte'), findsOneWidget);
  });

  testWidgets('D-pad moves between carousel and bottom bar during animation',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
    ],);
    addTearDown(router.dispose);
    final tvMode = TvModeNotifier()..enable();
    addTearDown(tvMode.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tvModeNotifierProvider.overrideWith((ref) => tvMode),
        sourceTypeProvider.overrideWith((ref) async => 'xtream'),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        activeSubscriptionProvider.overrideWith((ref) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        lastRefreshTimestampProvider.overrideWithBuild(
          (ref, notifier) => DateTime.now(),
        ),
      ],
      child: MaterialApp.router(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Home profile');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TvFocus>(find.byKey(const ValueKey('/vod')))
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('D-pad navigation wraps from the last carousel tile to TV',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
    ],);
    addTearDown(router.dispose);
    final tvMode = TvModeNotifier()..enable();
    addTearDown(tvMode.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tvModeNotifierProvider.overrideWith((ref) => tvMode),
        sourceTypeProvider.overrideWith((ref) async => 'xtream'),
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        activeSubscriptionProvider.overrideWith((ref) => null),
        favoritesProvider.overrideWithBuild((ref, notifier) => {}),
        lastRefreshTimestampProvider.overrideWithBuild(
          (ref, notifier) => DateTime.now(),
        ),
      ],
      child: MaterialApp.router(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),);
    await tester.pumpAndSettle();

    final controller =
        tester.widget<PageView>(find.byType(PageView)).controller!;
    controller.jumpToPage(8);
    await tester.pumpAndSettle();
    final lastTile = find.byKey(const ValueKey('/radio'));
    tester.widget<TvFocus>(lastTile).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.page, closeTo(0, 0.01));
    expect(find.byKey(const ValueKey('/live')), findsOneWidget);
    expect(
      tester
          .widget<TvFocus>(find.byKey(const ValueKey('/live')))
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TvFocus>(lastTile).focusNode!.hasPrimaryFocus,
      isTrue,
    );
    expect(
      tester.widget<PageView>(find.byType(PageView)).controller!.page,
      closeTo(8, 0.01),
    );
    expect(tester.takeException(), isNull);
  });
}
