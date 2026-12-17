import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/core/utils/focus_dwell_warmer.dart';

class _Item {
  const _Item(this.id);
  final int id;
}

void main() {
  const dwell = Duration(seconds: 1);
  const gap = Duration(seconds: 3);

  FocusDwellWarmer<_Item> build(List<int> warmed, {Future<void> Function(_Item)? warm}) =>
      FocusDwellWarmer<_Item>(
        dwell: dwell,
        minGap: gap,
        warm: warm ??
            (item) async {
              warmed.add(item.id);
            },
      );

  test('ne réchauffe que l\'élément resté focalisé assez longtemps', () {
    fakeAsync((async) {
      final warmed = <int>[];
      final warmer = build(warmed);
      const a = _Item(1);
      const b = _Item(2);

      warmer.focusChanged(a, true);
      async.elapse(const Duration(milliseconds: 400));
      warmer.focusChanged(a, false);
      warmer.focusChanged(b, true);
      async.elapse(const Duration(milliseconds: 999));
      expect(warmed, isEmpty);

      async.elapse(const Duration(milliseconds: 2));
      expect(warmed, [2]);
      warmer.dispose();
    });
  });

  test('espace deux préchauffages de minGap et en traite un seul à la fois', () {
    fakeAsync((async) {
      final warmed = <int>[];
      final warmer = build(warmed);
      const a = _Item(1);
      const b = _Item(2);

      warmer.focusChanged(a, true);
      async.elapse(dwell);
      expect(warmed, [1]);

      warmer.focusChanged(a, false);
      warmer.focusChanged(b, true);
      async.elapse(dwell);
      expect(warmed, [1], reason: 'trop tôt après le précédent');

      async.elapse(const Duration(seconds: 2, milliseconds: 1));
      expect(warmed, [1, 2]);
      warmer.dispose();
    });
  });

  test('attend la fin du préchauffage en cours', () {
    fakeAsync((async) {
      final warmed = <int>[];
      final slow = Completer<void>();
      final warmer = build(
        warmed,
        warm: (item) {
          warmed.add(item.id);
          return item.id == 1 ? slow.future : Future<void>.value();
        },
      );
      const a = _Item(1);
      const b = _Item(2);

      warmer.focusChanged(a, true);
      async.elapse(dwell);
      warmer.focusChanged(a, false);
      warmer.focusChanged(b, true);
      async.elapse(const Duration(seconds: 10));
      expect(warmed, [1]);

      slow.complete();
      async.flushMicrotasks();
      expect(warmed, [1, 2]);
      warmer.dispose();
    });
  });

  test('ne réchauffe pas deux fois le même élément et survit aux erreurs', () {
    fakeAsync((async) {
      final warmed = <int>[];
      final warmer = build(
        warmed,
        warm: (item) async {
          warmed.add(item.id);
          throw StateError('boom');
        },
      );
      const a = _Item(1);

      warmer.focusChanged(a, true);
      async.elapse(dwell);
      warmer.focusChanged(a, false);
      warmer.focusChanged(a, true);
      async.elapse(const Duration(seconds: 10));
      expect(warmed, [1]);
      warmer.dispose();
    });
  });

  test('dispose annule tout', () {
    fakeAsync((async) {
      final warmed = <int>[];
      final warmer = build(warmed);

      warmer.focusChanged(const _Item(1), true);
      warmer.dispose();
      async.elapse(const Duration(seconds: 10));
      expect(warmed, isEmpty);
    });
  });
}
