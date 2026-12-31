import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'common_widget_test_harness.dart';

void main() {
  group('ErrorState 렌더링', () {
    testWidgets('메시지와 기본 아이콘이 렌더링된다', (tester) async {
      await pumpCommonWidget(tester, const ErrorState(message: '문제가 발생했습니다'));

      expect(find.text('문제가 발생했습니다'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    });

    testWidgets('icon을 지정하면 해당 아이콘으로 대체된다', (tester) async {
      await pumpCommonWidget(
        tester,
        const ErrorState(message: '오프라인', icon: Icons.wifi_off_rounded),
      );

      expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
    });

    testWidgets('onRetry 미지정 시 재시도 버튼이 없다', (tester) async {
      await pumpCommonWidget(tester, const ErrorState(message: '문제가 발생했습니다'));

      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('onRetry 지정 시 재시도 버튼이 렌더링된다', (tester) async {
      await pumpCommonWidget(
        tester,
        ErrorState(message: '문제가 발생했습니다', onRetry: () {}),
      );

      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.text('retry'.tr()), findsOneWidget);
    });
  });

  group('ErrorState 상호작용', () {
    testWidgets('재시도 버튼을 탭하면 onRetry가 호출된다', (tester) async {
      var retried = false;
      await pumpCommonWidget(
        tester,
        ErrorState(message: '문제가 발생했습니다', onRetry: () => retried = true),
      );

      await tester.tap(find.byType(FilledButton));
      expect(retried, true);
    });
  });

  group('ErrorState — 스크롤 화면 안의 한 구획', () {
    // 회귀: 구획 안의 오류 안내가 자체 스크롤을 둬, 그 위에서 시작한 당겨서 새로고침을
    // 안쪽 스크롤이 가져가 바깥 새로고침이 일어나지 않았다(검색 탭 페스티벌 캐러셀).
    testWidgets('오류 안내 위에서 당겨도 바깥 새로고침이 일어난다', (tester) async {
      var refreshed = 0;
      await pumpCommonWidget(
        tester,
        RefreshIndicator(
          onRefresh: () async => refreshed++,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              children: [
                ErrorState(message: '불러오지 못했어요', onRetry: () {}),
                const SizedBox(height: 1200),
              ],
            ),
          ),
        ),
      );

      await tester.fling(find.text('불러오지 못했어요'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(refreshed, 1);
    });

    // 회귀: 고정 높이(160) 상자 안에서 다시 시도 버튼이 상자 밖으로 밀려 보이지 않았다
    testWidgets('최소 높이 상자 안에서도 다시 시도 버튼을 누를 수 있다', (tester) async {
      var retried = 0;
      await pumpCommonWidget(
        tester,
        SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 160),
            child: ErrorState(message: '불러오지 못했어요', onRetry: () => retried++),
          ),
        ),
      );

      await tester.tap(find.byType(FilledButton));
      await tester.pump();

      expect(retried, 1);
    });
  });

  group('ErrorState — 화면을 채우는 자리', () {
    testWidgets('높이가 정해진 자리에서는 당겨서 새로고침이 되도록 스크롤을 둔다', (tester) async {
      var refreshed = 0;
      await pumpCommonWidget(
        tester,
        RefreshIndicator(
          onRefresh: () async => refreshed++,
          child: ErrorState(message: '불러오지 못했어요', onRetry: () {}),
        ),
      );

      await tester.fling(find.text('불러오지 못했어요'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(refreshed, 1);
    });
  });
}
