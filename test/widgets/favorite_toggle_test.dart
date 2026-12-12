import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:orbit_3d_flutter/features/favorites/widgets/favorite_toggle.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/favorite_entry.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/providers/favorites_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/favorites_service.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('favorite_toggle_test');
    Hive.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  testWidgets(
      'cœur rempli et rouge quand l\'entrée (sans profileId) est déjà favorite du profil courant',
      (tester) async {
    const entry = FavoriteEntry(
      type: ContentType.vod,
      id: '42',
      title: 'Le Film',
      streamUrl: 'http://cdn/vod/42.mkv',
    );

    late FavoritesService service;
    late ProviderContainer container;
    await tester.runAsync(() async {
      service = FavoritesService();
      await service.init();
      final subscription = Subscription(
        id: 'sub-a',
        name: 'A',
        type: SubscriptionType.m3u,
        createdAt: DateTime(2020),
      );
      container = ProviderContainer(
        overrides: [
          favoritesServiceProvider.overrideWithValue(service),
          activeSubscriptionProvider.overrideWith((ref) => subscription),
          subscriptionsProvider
              .overrideWithBuild((ref, notifier) => [subscription]),
          currentProfileProvider.overrideWithBuild(
            (ref, notifier) => UserProfile(
              id: 'test_profile',
              firstName: 'Test',
              dateOfBirth: DateTime(2000, 1, 1),
              gender: 'male',
              favoriteGenres: const [],
            ),
          ),
        ],
      );
      final notifier = container.read(favoritesProvider.notifier);
      for (var i = 0;
          i < 100 && notifier.forType(ContentType.vod).isNotEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await notifier.toggle(entry);
    });
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FavoriteToggle(entry: entry)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final icon = tester.widget<Icon>(
      find.descendant(
        of: find.byType(FavoriteToggle),
        matching: find.byType(Icon),
      ),
    );
    expect(icon.icon, Icons.favorite);
    expect(icon.color, const Color(0xFFFF5252));
    expect(find.byTooltip('Remove from favorites'), findsOneWidget);
  });

  testWidgets('missing scope is explained in the selected language',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        currentProfileProvider.overrideWithBuild((ref, notifier) => null),
        activeSubscriptionProvider.overrideWith((ref) => null),
        subscriptionsProvider.overrideWithBuild((ref, notifier) => []),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: FavoriteToggle(
              entry: FavoriteEntry(type: ContentType.vod, id: '1', title: 'X'),
            ),
          ),
        ),
      ),
    );

    expect(find.byTooltip('Add to favorites'), findsOneWidget);
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(
      find.text('An active profile and subscription are required.'),
      findsOneWidget,
    );
  });
}
