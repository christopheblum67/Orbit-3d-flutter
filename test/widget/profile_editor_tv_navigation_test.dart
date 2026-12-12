import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:orbit_3d_flutter/core/widgets/avatar_catalog.dart';
import 'package:orbit_3d_flutter/core/widgets/avatar_picker_grid.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/features/profile/profile_edit_screen.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

Widget _localizedApp(Widget child, {Locale? locale, TvModeNotifier? tvMode}) {
  return ProviderScope(
    overrides: [
      if (tvMode != null) tvModeNotifierProvider.overrideWithValue(tvMode),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
}

void main() {
  for (final locale in [const Locale('fr'), const Locale('ar')]) {
    testWidgets('discard dialog starts on cancel and supports D-pad in $locale',
        (tester) async {
      final router = GoRouter(routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/edit'),
              child: const Text('OPEN'),
            ),
          ),
        ),
        GoRoute(
          path: '/edit',
          builder: (context, state) => const ProfileEditScreen(),
        ),
      ],);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp.router(
          routerConfig: router,
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),);
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(TextFormField),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byType(TextFormField), 'Camille');
      await tester.tap(find.byTooltip(
        lookupAppLocalizations(locale).profileBack,
      ),);
      await tester.pumpAndSettle();
      final l = lookupAppLocalizations(locale);
      final dialog = find.byType(AlertDialog);
      final cancel = find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextButton, l.cancel),
      );
      expect(Focus.of(tester.element(cancel)).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(find.byType(ProfileEditScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip(l.profileBack));
      await tester.pumpAndSettle();
      expect(Focus.of(tester.element(cancel)).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      final leave = find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, l.profileLeave),
      );
      expect(Focus.of(tester.element(leave)).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('OPEN'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('gender choices are absent in every supported language',
      (tester) async {
    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(
        _localizedApp(const ProfileEditScreen(), locale: locale),
      );
      await tester.pumpAndSettle();
      final l = AppLocalizations.of(
        tester.element(find.byType(ProfileEditScreen)),
      );
      final scrollable = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byType(TextFormField),
        300,
        scrollable: scrollable,
      );
      expect(find.text(l.menuContinue), findsNothing,
          reason: locale.languageCode,);
      await tester.scrollUntilVisible(
        find.text(l.genreAdventure),
        300,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      for (final label in [
        l.noneOption,
        l.actorGenderMale,
        l.actorGenderFemale,
        l.onboardingOtherNetwork,
      ]) {
        expect(find.text(label), findsNothing, reason: locale.languageCode);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
      'profile editor and discard confirmation use the selected language',
      (tester) async {
    await tester.pumpWidget(
      _localizedApp(const ProfileEditScreen(), locale: const Locale('en')),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Create a profile'), findsOneWidget);
    expect(find.text('Avatar theme'), findsOneWidget);
    final scrollable = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(find.text('Adventure'), 300,
        scrollable: scrollable,);
    await tester.pumpAndSettle();
    expect(find.text('Adventure'), findsOneWidget);
    expect(find.text('Comedy'), findsOneWidget);
    expect(find.text('Aventure'), findsNothing);
    await tester.scrollUntilVisible(find.byType(TextFormField), -300,
        scrollable: scrollable,);
    expect(find.text('Continue'), findsNothing);
    await tester.enterText(find.byType(TextFormField), 'Camille');
    await tester.scrollUntilVisible(
      find.text('Create profile'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Create profile'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('Unsaved changes will be lost. Leave anyway?'),
        findsOneWidget,);
    expect(find.text('Leave'), findsOneWidget);
  });

  testWidgets('D-pad selects an avatar from the grid', (tester) async {
    String? selectedUrl;
    await tester.pumpWidget(
      _localizedApp(
        Scaffold(
          body: SingleChildScrollView(
            child: AvatarPickerGrid(
              categoryId: 'characters',
              selectedImageUrl: '',
              onAvatarSelected: (url) => selectedUrl = url,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    FocusScope.of(tester.element(find.byType(AvatarPickerGrid))).nextFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();

    expect(selectedUrl, selectableOrbit3DAvatars[1].imageUrl);
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(selectedUrl, contains('/avatar_collection/char_'));
  });

  testWidgets('favorite genres use the available width on a phone',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(480, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _localizedApp(const ProfileEditScreen(), locale: const Locale('fr')),
    );
    final scrollable = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Animation'),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    final actionY = tester.getTopLeft(find.text('Action')).dy;
    expect(tester.getTopLeft(find.text('Aventure')).dy, actionY);
    expect(tester.getTopLeft(find.text('Animation')).dy, actionY);
    final wrap = find
        .ancestor(
          of: find.text('Animation'),
          matching: find.byType(Wrap),
        )
        .first;
    final chip = find
        .ancestor(
          of: find.text('Animation'),
          matching: find.byType(AnimatedContainer),
        )
        .first;
    expect(tester.getRect(chip).right, closeTo(tester.getRect(wrap).right, 1));
    await tester.tap(find.text('Aventure'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('D-pad moves from profile name to next and into settings',
      (tester) async {
    await tester.pumpWidget(
      _localizedApp(const ProfileEditScreen()),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.scrollUntilVisible(
      find.byType(TextFormField),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'Camille');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();

    await tester.pumpAndSettle();

    expect(
        FocusManager.instance.primaryFocus?.debugLabel, 'profile.firstGenre',);
  });

  testWidgets('TV navigation validates the name and keeps D-pad editing',
      (tester) async {
    final tvMode = TvModeNotifier()..enable();
    addTearDown(tvMode.dispose);
    await tester.pumpWidget(
      _localizedApp(
        const ProfileEditScreen(),
        locale: const Locale('fr'),
        tvMode: tvMode,
      ),
    );
    final scrollable = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byType(TextFormField),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    final editable = find.descendant(
      of: find.byType(TextFormField),
      matching: find.byType(EditableText),
    );
    final name = tester.widget<EditableText>(editable);
    name.focusNode.requestFocus();
    await tester.pump();

    expect(tester.widget<EditableText>(editable).readOnly, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'profile.name');
    expect(find.text('Obligatoire'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(tester.widget<EditableText>(editable).readOnly, isFalse);
    await tester.enterText(find.byType(TextFormField), 'Zoë 李');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(
        FocusManager.instance.primaryFocus?.debugLabel, 'profile.firstGenre',);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'profile.name');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
        FocusManager.instance.primaryFocus?.debugLabel, 'profile.firstGenre',);
    expect(name.controller.text, 'Zoë 李');
  });

  testWidgets('TV can reach genres from the name in RTL', (tester) async {
    final tvMode = TvModeNotifier()..enable();
    addTearDown(tvMode.dispose);
    await tester.pumpWidget(
      _localizedApp(
        const ProfileEditScreen(),
        locale: const Locale('ar'),
        tvMode: tvMode,
      ),
    );
    final scrollable = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byType(TextFormField),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    final editable = find.descendant(
      of: find.byType(TextFormField),
      matching: find.byType(EditableText),
    );
    final name = tester.widget<EditableText>(editable);
    name.controller!.text = 'Camille';
    name.focusNode.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(
        FocusManager.instance.primaryFocus?.debugLabel, 'profile.firstGenre',);
  });
}
