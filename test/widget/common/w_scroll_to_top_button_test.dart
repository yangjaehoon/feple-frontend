import 'package:feple/common/widget/w_scroll_to_top_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'common_widget_test_harness.dart';

void main() {
  testWidgets('누르면 목록을 맨 위로 올린다', (tester) async {
    final controller = ScrollController(initialScrollOffset: 500);
    addTearDown(controller.dispose);
    await pumpCommonWidget(
      tester,
      Stack(
        children: [
          ListView(controller: controller, children: const [SizedBox(height: 3000)]),
          ScrollToTopButton(controller: controller, heroTag: 'test'),
        ],
      ),
    );
    expect(controller.offset, 500);

    await tester.tap(find.byType(ScrollToTopButton));
    await tester.pumpAndSettle();

    expect(controller.offset, 0);
  });
}
