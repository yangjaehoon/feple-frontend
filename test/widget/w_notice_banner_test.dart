import 'package:feple/common/data/preference/app_preferences.dart';
import 'package:feple/common/data/preference/prefs.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/common/widget/w_notice_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(Widget child) => CustomThemeHolder(
      theme: CustomTheme.light,
      changeTheme: (_) {},
      child: MaterialApp(home: child),
    );

void main() {
  // AppPreferences._prefs는 late final이라 init은 프로세스(테스트 파일)당 1회만 가능.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
  });

  setUp(() async {
    // 각 테스트를 독립시키기 위해 이전 테스트가 남긴 dismissed 값을 지운다.
    await AppPreferences.setValue<String>(Prefs.dismissedNoticeMessage, null);
  });

  group('NoticeBanner', () {
    testWidgets('message가 null이면 배너 없이 child만 보여준다', (tester) async {
      await tester.pumpWidget(_host(
        const NoticeBanner(message: null, child: Text('content')),
      ));

      expect(find.text('content'), findsOneWidget);
      expect(find.byIcon(Icons.campaign_outlined), findsNothing);
    });

    testWidgets('message가 있으면 배너와 child를 함께 보여준다', (tester) async {
      await tester.pumpWidget(_host(
        const NoticeBanner(message: '공지사항입니다', child: Text('content')),
      ));

      expect(find.text('공지사항입니다'), findsOneWidget);
      expect(find.text('content'), findsOneWidget);
    });

    // 회귀: Scaffold 바깥에 놓여 Material 조상이 없어, 문구가 기본 오류 스타일(노란 밑줄·
    // 고정폭 글꼴)로 그려졌다 — 메인 화면은 배너를 Scaffold 위에 감싼다
    testWidgets('Scaffold 바깥에 놓여도 문구가 오류 스타일로 그려지지 않는다', (tester) async {
      await tester.pumpWidget(_host(
        const NoticeBanner(message: '공지사항입니다', child: SizedBox()),
      ));

      final style = tester
          .widget<RichText>(find.descendant(
              of: find.text('공지사항입니다'), matching: find.byType(RichText)))
          .text
          .style!;
      expect(style.decoration, isNot(TextDecoration.underline));
      expect(style.fontFamily, isNot('monospace'));
    });

    testWidgets('닫기를 누르면 배너가 사라지고 같은 문구로 다시 안 뜬다', (tester) async {
      await tester.pumpWidget(_host(
        const NoticeBanner(message: '공지', child: Text('content')),
      ));
      expect(find.text('공지'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();

      expect(find.text('공지'), findsNothing);
      expect(Prefs.dismissedNoticeMessage.get(), '공지');

      // 같은 문구로 새로 pumpWidget해도(예: 앱 재시작) 다시 뜨지 않는다.
      await tester.pumpWidget(_host(
        const NoticeBanner(message: '공지', child: Text('content')),
      ));
      expect(find.text('공지'), findsNothing);
    });

    testWidgets('배너 아래에 상태 표시줄 높이의 빈칸이 생기지 않는다', (tester) async {
      const bodyKey = Key('body');
      await tester.pumpWidget(_host(
        const MediaQuery(
          data: MediaQueryData(
            size: Size(800, 600),
            padding: EdgeInsets.only(top: 40),
            viewPadding: EdgeInsets.only(top: 40),
          ),
          child: NoticeBanner(
            message: '공지',
            child: SafeArea(child: SizedBox.expand(key: bodyKey)),
          ),
        ),
      ));
      final bannerBottom = tester
          .getBottomLeft(find
              .ancestor(of: find.text('공지'), matching: find.byType(Container))
              .first)
          .dy;
      expect(tester.getTopLeft(find.byKey(bodyKey)).dy, bannerBottom);

      // 배너가 없으면 상태 표시줄 여백이 돌아온다
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(bodyKey)).dy, 40);
    });

    testWidgets('배너를 닫아도 본문의 상태가 유지된다', (tester) async {
      await tester.pumpWidget(_host(
        const NoticeBanner(message: '공지', child: Scaffold(body: TextField())),
      ));
      await tester.enterText(find.byType(TextField), '작성 중');

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();

      expect(find.text('작성 중'), findsOneWidget);
    });

    testWidgets('닫은 뒤 문구가 바뀌면 다시 뜬다', (tester) async {
      await Prefs.dismissedNoticeMessage.set('옛 공지');

      await tester.pumpWidget(_host(
        const NoticeBanner(message: '새 공지', child: Text('content')),
      ));

      expect(find.text('새 공지'), findsOneWidget);
    });
  });
}
