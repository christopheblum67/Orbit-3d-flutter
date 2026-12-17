import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_grid_2d_view.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_timeline.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_timeline_controller.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

void main() {
  test('le pas d\'étiquetage de la frise suit le zoom', () {
    expect(timelineLabelStepMinutes(4.0), 30);
    expect(timelineLabelStepMinutes(2.4), 30);
    expect(timelineLabelStepMinutes(2.0), 60);
    expect(timelineLabelStepMinutes(1.2), 60);
    expect(timelineLabelStepMinutes(1.0), 120);
  });

  testWidgets('la frise écrit une heure toutes les 30 min et la pastille '
      '« Maintenant » par-dessus', (tester) async {
    final day = DateTime.now();
    final midnight = DateTime(day.year, day.month, day.day);
    final controller = EpgTimelineController(
      gridStartTime: midnight,
      pixelsPerMinute: 4.0,
    );
    addTearDown(controller.dispose);
    controller.now.value = DateTime.now();
    controller.gridOffset.value =
        controller.timeToPixels(controller.now.value) - 200;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 48,
            child: EpgTimeline(controller: controller, nowLabel: 'Maintenant'),
          ),
        ),
      ),
    );

    final box = tester.renderObject(
      find.descendant(
        of: find.byType(EpgTimeline),
        matching: find.byType(CustomPaint),
      ),
    );
    // 600 px à 4 px/min = 150 min visibles : au moins 5 étiquettes de 30 min,
    // puis la pastille (rectangle arrondi) et son texte, peints en dernier.
    expect(
      box,
      paints
        ..paragraph()
        ..paragraph()
        ..paragraph()
        ..paragraph()
        ..paragraph()
        ..rrect()
        ..paragraph(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('la grille affiche des squelettes tant que le chargement dure',
      (tester) async {
    Widget grid({required bool loading}) => MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 500,
              height: 700,
              child: EpgGrid2DView(
                channels: const ['TF1'],
                epgData: const {},
                loading: loading,
              ),
            ),
          ),
        );

    dynamic gridPainter() => tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(EpgGrid2DView),
            matching: find.byType(CustomPaint),
          ),
        )
        .firstWhere(
          (paint) => paint.painter?.runtimeType.toString() == '_EpgGridPainter',
        )
        .painter;

    await tester.pumpWidget(grid(loading: true));
    await tester.pump();
    final dynamic loadingPainter = gridPainter();
    expect(loadingPainter.skeleton, isTrue);

    await tester.pumpWidget(grid(loading: false));
    await tester.pump();
    final dynamic loadedPainter = gridPainter();
    expect(loadedPainter.skeleton, isFalse);
    expect(loadedPainter.shouldRepaint(loadingPainter), isTrue);
    expect(tester.takeException(), isNull);
  });
}
