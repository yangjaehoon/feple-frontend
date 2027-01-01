import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/common/widget/w_offline_banner.dart';
import 'package:feple/common/widget/w_secondary_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('OfflineBanner 렌더링', () {
    testWidgets('child를 보여준다', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();

      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('ko'), Locale('en')],
          startLocale: const Locale('ko'),
          fallbackLocale: const Locale('ko'),
          path: 'assets/translations',
          useOnlyLangCode: true,
          child: CustomThemeHolder(
            theme: CustomTheme.light,
            changeTheme: (_) {},
            child: const MaterialApp(
              home: Scaffold(body: OfflineBanner(child: Text('본문'))),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('본문'), findsOneWidget);
      // 초기 상태는 온라인으로 가정 — 배너 텍스트는 트리에 존재하지만 높이 0으로 접혀 있다.
      expect(find.text('offline_banner'.tr()), findsOneWidget);
    });

    // 회귀: 메인·축제 상세 화면은 배너를 Scaffold 위에 감싸 Material 조상이 없어, 문구가
    // 기본 오류 스타일(노란 밑줄·고정폭 글꼴)로 그려졌다
    testWidgets('Scaffold 바깥에 놓여도 문구가 오류 스타일로 그려지지 않는다', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();

      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('ko'), Locale('en')],
          startLocale: const Locale('ko'),
          fallbackLocale: const Locale('ko'),
          path: 'assets/translations',
          useOnlyLangCode: true,
          child: CustomThemeHolder(
            theme: CustomTheme.light,
            changeTheme: (_) {},
            child: const MaterialApp(home: OfflineBanner(child: SizedBox())),
          ),
        ),
      );
      await tester.pump();

      final style = tester
          .widget<RichText>(find.descendant(
              of: find.text('offline_banner'.tr()),
              matching: find.byType(RichText)))
          .text
          .style!;
      expect(style.decoration, isNot(TextDecoration.underline));
      expect(style.fontFamily, isNot('monospace'));
    });
  });

  group('OfflineBanner 연결 끊김', () {
    const statusBarHeight = 40.0;
    const methodChannel =
        MethodChannel('dev.fluttercommunity.plus/connectivity');
    const eventChannel =
        EventChannel('dev.fluttercommunity.plus/connectivity_status');

    setUp(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(methodChannel, (_) async => ['none']);
      messenger.setMockStreamHandler(
          eventChannel, MockStreamHandler.inline(onListen: (_, _) {}));
      addTearDown(() {
        messenger.setMockMethodCallHandler(methodChannel, null);
        messenger.setMockStreamHandler(eventChannel, null);
      });
    });

    Future<void> pumpOffline(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(
        CustomThemeHolder(
          theme: CustomTheme.light,
          changeTheme: (_) {},
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(800, 600),
                padding: EdgeInsets.only(top: statusBarHeight),
                viewPadding: EdgeInsets.only(top: statusBarHeight),
              ),
              child: OfflineBanner(child: child),
            ),
          ),
        ),
      );
      await tester.pump(); // 연결 상태 조회 결과가 도착한다
      await tester.pumpAndSettle();
    }

    final bannerText = find.text('offline_banner'.tr());

    testWidgets('배너가 제목 줄의 뒤로가기 버튼을 가리지 않는다', (tester) async {
      var backCount = 0;
      await pumpOffline(
        tester,
        Scaffold(
          body: Column(
            children: [
              SecondaryAppBar(title: '제목', onBackPressed: () => backCount++),
            ],
          ),
        ),
      );

      final bannerBottom = tester.getBottomLeft(bannerText).dy;
      final appBarTop = tester.getTopLeft(find.byType(SecondaryAppBar)).dy;
      expect(bannerBottom, greaterThan(statusBarHeight));
      expect(appBarTop, greaterThanOrEqualTo(bannerBottom));
      // 상태 표시줄 여백이 배너 아래에 한 번 더 생기지 않는다
      final backIconTop = tester
          .getTopLeft(find.byIcon(Icons.arrow_back_ios_rounded))
          .dy;
      expect(backIconTop - bannerBottom, lessThan(statusBarHeight));

      await tester.tap(find.byIcon(Icons.arrow_back_ios_rounded));
      expect(backCount, 1);
    });

    testWidgets('배너 안에 배너가 있어도 한 줄만 보인다', (tester) async {
      await pumpOffline(
          tester, const OfflineBanner(child: Scaffold(body: Text('본문'))));

      expect(bannerText, findsOneWidget);
      expect(find.text('본문'), findsOneWidget);
    });
  });
}
