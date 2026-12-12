import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/core/navigation/detail_stack_guard.dart';

void main() {
  testWidgets('detail pages never stack beyond the limit', (tester) async {
    late GoRouter router;
    router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const Text('home')),
        GoRoute(path: '/vod/detail', builder: (_, __) => const Text('vod')),
        GoRoute(path: '/actor/detail', builder: (_, __) => const Text('actor')),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    for (var i = 0; i < 9; i++) {
      router.pushDetail(i.isEven ? '/vod/detail' : '/actor/detail');
      await tester.pumpAndSettle();
    }

    expect(
      detailStackDepth(router.routerDelegate.currentConfiguration),
      kMaxStackedDetailPages,
    );
    for (var i = 0; i < kMaxStackedDetailPages; i++) {
      router.pop();
      await tester.pumpAndSettle();
    }
    expect(find.text('home'), findsOneWidget);
  });
}
