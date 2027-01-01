import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/exception/banned_word_exception.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_diary_model.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/screen/main/tab/my_page/s_write_festival_diary.dart';
import 'package:feple/service/festival_diary_service.dart';
import 'package:feple/service/festival_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockFestivalDiaryService extends Mock implements FestivalDiaryService {}

class MockFestivalService extends Mock implements FestivalService {}

final _festival = FestivalModel(
  id: 7,
  title: '펜타포트',
  description: '',
  location: '인천',
  startDate: '2026-08-01',
  endDate: '2026-08-03',
  posterUrl: '',
);

void main() {
  late MockFestivalDiaryService diaryService;
  late MockFestivalService festivalService;

  setUpAll(() => registerFallbackValue(DiaryVisibility.private_));

  setUp(() {
    diaryService = MockFestivalDiaryService();
    festivalService = MockFestivalService();
    if (sl.isRegistered<FestivalDiaryService>()) {
      sl.unregister<FestivalDiaryService>();
    }
    if (sl.isRegistered<FestivalService>()) sl.unregister<FestivalService>();
    sl.registerSingleton<FestivalDiaryService>(diaryService);
    sl.registerSingleton<FestivalService>(festivalService);
  });

  tearDown(() {
    sl.unregister<FestivalDiaryService>();
    sl.unregister<FestivalService>();
  });

  Future<void> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
          child: const MaterialApp(home: WriteFestivalDiaryScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> selectFestival(WidgetTester tester) async {
    await tester.tap(find.text('tab_concert'.tr()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('펜타포트'));
    await tester.pumpAndSettle();
  }

  String? contentError(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).decoration?.errorText;

  testWidgets('페스티벌 목록을 못 불러오면 알리고, 다시 시도하면 고를 수 있다', (tester) async {
    when(() => festivalService.fetchAll()).thenThrow(Exception('서버 오류'));
    await pump(tester);
    expect(find.text('err_fetch_data'.tr()), findsOneWidget);

    when(() => festivalService.fetchAll()).thenAnswer((_) async => [_festival]);
    await tester.tap(find.text('retry'.tr()));
    await tester.pump();
    await tester.pump();
    await selectFestival(tester);

    expect(find.text('펜타포트'), findsOneWidget);
  });

  testWidgets('금칙어로 거절되면 내용 칸에 이유를 보여주고, 고치면 지운다', (tester) async {
    when(() => festivalService.fetchAll()).thenAnswer((_) async => [_festival]);
    when(() => diaryService.create(
          festivalId: 7,
          content: any(named: 'content'),
          visibility: any(named: 'visibility'),
          images: any(named: 'images'),
        )).thenThrow(const BannedWordException('content'));
    await pump(tester);
    await selectFestival(tester);
    await tester.enterText(find.byType(TextField), '쓰던 일기');

    await tester.tap(find.text('done'.tr()));
    await tester.pumpAndSettle();
    expect(contentError(tester), 'post_banned_word'.tr());
    // 긴 일기에서는 입력칸 아래 문구가 안 보일 수 있어 스낵바로도 알린다
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('post_banned_word'.tr()),
      ),
      findsOneWidget,
    );
    expect(find.text('쓰던 일기'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '고친 일기');
    await tester.pump();
    expect(contentError(tester), isNull);
  });
}
