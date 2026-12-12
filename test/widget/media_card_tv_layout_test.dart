import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/core/widgets/media_card.dart';

void main() {
  Future<int> columns(WidgetTester tester, Size screenSize) async {
    late int count;

    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: screenSize),
        child: Builder(
          builder: (context) {
            final delegate = mediaCardGridDelegate(context);
            count = delegate is SliverGridDelegateWithFixedCrossAxisCount
                ? delegate.crossAxisCount
                : -1;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    return count;
  }

  testWidgets('uses fixed five-column grid on TV, adaptive on phones', (tester) async {
    expect(await columns(tester, const Size(1280, 720)), 5);
    expect(await columns(tester, const Size(390, 844)), -1);
  });
}