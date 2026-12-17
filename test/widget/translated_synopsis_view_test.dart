import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/features/widgets/translated_synopsis_view.dart';
import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/providers/synopsis_translation_provider.dart';
import 'package:orbit_3d_flutter/services/synopsis_translation_service.dart';

Widget _app(TranslatedSynopsis result, {required String raw}) => ProviderScope(
      overrides: [
        translatedSynopsisProvider.overrideWith((ref, arg) async => result),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TranslatedSynopsisView(title: 'Un titre', rawSynopsis: raw),
        ),
      ),
    );

Color? _textColor(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

void main() {
  testWidgets('Google-translated synopsis keeps the normal text color',
      (tester) async {
    await tester.pumpWidget(
      _app(
        const TranslatedSynopsis(
          text: 'Synopsis traduit automatiquement.',
          source: SynopsisSource.googleTranslate,
          detectedLanguage: 'en',
        ),
        raw: 'English synopsis.',
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(
      _textColor(tester, 'Synopsis traduit automatiquement.'),
      scheme.onSurface,
    );
    expect(find.text('Traduit par Google'), findsOneWidget);
  });

  testWidgets('TMDB-localized synopsis is also indicated as translated',
      (tester) async {
    await tester.pumpWidget(
      _app(
        const TranslatedSynopsis(
          text: 'Un synopsis fourni par TMDB.',
          source: SynopsisSource.tmdb,
          detectedLanguage: 'fr',
        ),
        raw: 'Original English text.',
      ),
    );
    await tester.pumpAndSettle();

    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(
      _textColor(tester, 'Un synopsis fourni par TMDB.'),
      scheme.onSurface,
    );
    expect(find.text('Synopsis TMDB'), findsOneWidget);
  });

  testWidgets('original synopsis shows no translation badge', (tester) async {
    await tester.pumpWidget(
      _app(
        const TranslatedSynopsis(
          text: 'Un synopsis original.',
          source: SynopsisSource.original,
          detectedLanguage: 'fr',
        ),
        raw: 'Un synopsis original.',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Un synopsis original.'), findsOneWidget);
    expect(find.text('Traduit par Google'), findsNothing);
    expect(find.text('Synopsis TMDB'), findsNothing);
  });
}
