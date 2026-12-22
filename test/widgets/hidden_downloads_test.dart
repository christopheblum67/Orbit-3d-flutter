import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/features/downloads/downloads_screen.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/models/user_preferences.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/providers/preferences_provider.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';

class _FixedCategoryFilter extends VodCategoryFilterNotifier {
  _FixedCategoryFilter(this.value);

  final VodCategoryFilter value;

  @override
  VodCategoryFilter build() => value;
}

void main() {
  final hiddenTask = DownloadTask(
    id: '7',
    mediaItemId: 'film',
    title: 'Film masqué',
    streamUrl: 'https://example.test/film',
    contentType: 'vod',
    status: DownloadStatus.completed,
    createdAt: DateTime(2026),
  );

  UserProfile profile({String? pin}) => UserProfile(
        id: 'p',
        firstName: 'Alex',
        dateOfBirth: DateTime(1990),
        gender: '',
        favoriteGenres: const [],
        pinHash: pin,
      );

  Future<List<String>> pumpList(
    WidgetTester tester, {
    UserProfile? currentProfile,
    DownloadTask? task,
    ContentFilter? filter,
    VodCategoryFilter categories = const VodCategoryFilter(subscriptionId: ''),
  }) async {
    final deleted = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => Scaffold(
            body: DownloadList(
              tasks: [task ?? hiddenTask],
              onDelete: (id) async => deleted.add(id),
            ),
          ),
        ),
        GoRoute(
          path: '/profile/pin',
          builder: (context, _) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => context.pop(true),
                  child: const Text('PIN bon'),
                ),
                TextButton(
                  onPressed: () => context.pop(false),
                  child: const Text('PIN faux'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        contentFilterProvider.overrideWithValue(
          filter ??
              ContentFilter(
                hiddenContentIds: {'film'},
                hideAdultContent: false,
                hideViolentContent: false,
              ),
        ),
        vodCategoryFilterProvider
            .overrideWith(() => _FixedCategoryFilter(categories)),
        activeSubscriptionProvider.overrideWithValue(null),
        preferencesProvider
            .overrideWithBuild((ref, notifier) => const UserPreferences()),
        currentProfileProvider
            .overrideWithBuild((ref, notifier) => currentProfile),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),);
    await tester.pumpAndSettle();
    return deleted;
  }

  testWidgets('un téléchargement masqué reste invisible mais supprimable',
      (tester) async {
    final deleted = await pumpList(tester);

    expect(find.text('Film masqué'), findsNothing);
    await tester.tap(find.text('Afficher les téléchargements masqués'));
    await tester.pumpAndSettle();

    expect(find.text('Téléchargements masqués'), findsOneWidget);
    expect(find.text('Film masqué'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer ce téléchargement ?'), findsOneWidget);
    expect(deleted, isEmpty);

    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await tester.pumpAndSettle();
    expect(deleted, ['7']);
    expect(find.text('Téléchargements masqués'), findsNothing);
  });

  testWidgets('avec un ancien filtre de contenu et un code de profil, le code '
      'est demandé avant d\'afficher', (tester) async {
    await pumpList(tester, currentProfile: profile(pin: '1234'));

    await tester.tap(find.text('Afficher les téléchargements masqués'));
    await tester.pumpAndSettle();
    expect(find.text('PIN faux'), findsOneWidget);

    await tester.tap(find.text('PIN faux'));
    await tester.pumpAndSettle();
    expect(find.text('Téléchargements masqués'), findsNothing);
    expect(find.text('Film masqué'), findsNothing);

    await tester.tap(find.text('Afficher les téléchargements masqués'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PIN bon'));
    await tester.pumpAndSettle();
    expect(find.text('Téléchargements masqués'), findsOneWidget);
    expect(find.text('Film masqué'), findsOneWidget);
  });

  testWidgets('catégories masquées seules : aucun code, même avec un profil '
      'protégé (cas réel de la TV : ancien téléchargement sans fiche)',
      (tester) async {
    final legacy = DownloadTask(
      id: '9',
      mediaItemId: 'serie',
      title: 'Ancienne série',
      streamUrl: 'https://example.test/serie',
      contentType: 'series',
      status: DownloadStatus.completed,
      createdAt: DateTime(2026),
    );
    await pumpList(
      tester,
      currentProfile: profile(pin: '1234'),
      task: legacy,
      filter: const ContentFilter.none(),
      categories: const VodCategoryFilter(
        subscriptionId: 'sub',
        hiddenSeriesCategoryIds: {'cat'},
      ),
    );

    expect(
      find.text('1 téléchargement(s) masqué(s) par vos catégories masquées.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Afficher les téléchargements masqués'));
    await tester.pumpAndSettle();

    expect(find.text('PIN bon'), findsNothing);
    expect(find.text('Téléchargements masqués'), findsOneWidget);
    expect(find.text('Ancienne série'), findsOneWidget);
  });
}
