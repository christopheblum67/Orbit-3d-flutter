import 'package:orbit_3d_flutter/l10n/app_delegates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/features/downloads/downloads_screen.dart';
import 'package:orbit_3d_flutter/core/utils/device_info.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/tv_mode_provider.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';

void main() {
  testWidgets('la télécommande atteint les actions du téléchargement échoué',
      (tester) async {
    var opened = 0;
    var retried = 0;
    var deleted = 0;
    final task = DownloadTask(
      id: '1',
      mediaItemId: 'film',
      title: 'Film',
      streamUrl: 'https://example.test/film',
      contentType: 'vod',
      status: DownloadStatus.failed,
      errorMessage: 'Certificat non valide',
      createdAt: DateTime(2026),
    );

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadTile(
            task: task,
            onTap: () => opened++,
            onRetry: () => retried++,
            onDelete: () => deleted++,
            onPause: () {},
            onResume: () {},
            onCancel: () {},
          ),
        ),
      ),
    ),);
    expect(find.text('Certificat non valide'), findsOneWidget);

    Focus.of(tester.element(find.text('Film'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Réessayer'))).hasPrimaryFocus,
        isTrue,);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(retried, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Supprimer'))).hasPrimaryFocus,
        isTrue,);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(deleted, 1);
  });

  Future<void> pumpActive(
    WidgetTester tester,
    DownloadTask task,
  ) async {
    final tv = TvModeController();
    addTearDown(tv.dispose);
    await tv.updateFromDetection(const DeviceDetectionResult(
        deviceType: DeviceType.tv, isTv: true, confidence: 1,),);
    tv.enable();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tvModeControllerProvider.overrideWithValue(tv),
        contentFilterProvider.overrideWithValue(const ContentFilter.none()),
        activeSubscriptionProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadList(tasks: [task]),
        ),
      ),
    ),);
    await tester.pump();
  }

  DownloadTask active({required int total}) => DownloadTask(
        id: '2',
        mediaItemId: 'film',
        title: 'Film',
        streamUrl: 'https://example.test/film',
        contentType: 'vod',
        status: DownloadStatus.downloading,
        progress: DownloadProgress(
          bytesDownloaded: 40 * 1024 * 1024,
          totalBytes: total,
        ),
        createdAt: DateTime(2026),
      );

  testWidgets('taille inconnue : barre indéterminée, pas un 0 % à l\'arrêt',
      (tester) async {
    await pumpActive(tester, active(total: 0));
    expect(
      tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      ).value,
      isNull,
    );

    await pumpActive(tester, active(total: 100 * 1024 * 1024));
    expect(
      tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      ).value,
      closeTo(0.4, 0.001),
    );
  });

  testWidgets('la tuile ciblée reste entièrement dans l\'écran',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpActive(tester, active(total: 100 * 1024 * 1024));
    Focus.of(tester.element(find.text('Film'))).requestFocus();
    await tester.pumpAndSettle();

    // Un agrandissement ×1,10 d'une tuile pleine largeur la rognait sur les
    // deux bords de l'écran.
    final scaled = find.descendant(
      of: find.byType(DownloadTile),
      matching: find.byType(Transform),
    );
    final rect = tester.getRect(scaled.first);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(960));
  });
}
