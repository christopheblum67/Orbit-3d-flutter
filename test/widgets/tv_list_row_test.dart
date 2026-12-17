import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_choice_dialog.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_list_row.dart';

Widget _app(Widget child) => ProviderScope(
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  testWidgets('TvListRow shows a focus ring and activates on OK',
      (tester) async {
    var activated = 0;
    await tester.pumpWidget(_app(
      TvListRow(
        autofocus: true,
        onActivate: () => activated++,
        child: const ListTile(title: Text('Row')),
      ),
    ),);
    await tester.pump();

    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(TvListRow),
        matching: find.byWidgetPredicate(
          (w) => w is Material && w.shape is RoundedRectangleBorder,
        ),
      ),
    );
    final side = (material.shape! as RoundedRectangleBorder).side;
    expect(side.color, isNot(Colors.transparent));

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(activated, 1);
  });

  testWidgets('a disabled TvListRow is not reachable by the D-pad',
      (tester) async {
    await tester.pumpWidget(_app(
      const Column(
        children: [
          TvListRow(
            enabled: false,
            child: ListTile(title: Text('Off')),
          ),
        ],
      ),
    ),);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(TvListRow),
        matching: find.byType(TvFocus),
      ),
      findsNothing,
    );
  });

  testWidgets('choice dialog focuses the current value and returns the pick',
      (tester) async {
    String? picked;
    await tester.pumpWidget(_app(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            picked = await showTvChoiceDialog<String>(
              context: context,
              title: 'Pick',
              selected: 'b',
              choices: const [
                TvChoice('a', 'Alpha'),
                TvChoice('b', 'Beta'),
                TvChoice('c', 'Gamma'),
              ],
            );
          },
          child: const Text('open'),
        ),
      ),
    ),);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(picked, 'c');
  });
}
