import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_diary_model.dart';
import 'package:feple/screen/main/tab/my_page/s_festival_diary_list.dart';
import 'package:feple/service/festival_diary_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockFestivalDiaryService extends Mock implements FestivalDiaryService {}

FestivalDiaryModel _diary(String title) => FestivalDiaryModel.fromJson({
      'id': 1,
      'festivalId': 10,
      'festivalTitle': title,
      'content': '내용',
      'visibility': 'PRIVATE',
    });

void main() {
  late MockFestivalDiaryService service;

  setUp(() {
    service = MockFestivalDiaryService();
    if (sl.isRegistered<FestivalDiaryService>()) {
      sl.unregister<FestivalDiaryService>();
    }
    sl.registerSingleton<FestivalDiaryService>(service);
  });

  tearDown(() => sl.unregister<FestivalDiaryService>());

  Future<void> pump(WidgetTester tester) async {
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
          child: const MaterialApp(home: FestivalDiaryListScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('새로고침에 실패해도 보던 일기를 유지하고 알린다', (tester) async {
    when(() => service.getMyDiaries())
        .thenAnswer((_) async => [_diary('펜타포트')]);
    await pump(tester);

    when(() => service.getMyDiaries())
        .thenAnswer((_) async => throw Exception('서버 오류'));
    await tester.fling(find.text('펜타포트'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(find.text('펜타포트'), findsOneWidget);
    expect(find.text('err_fetch_data'.tr()), findsOneWidget);
  });

  testWidgets('오류 화면에서 당기면 다시 불러온다', (tester) async {
    when(() => service.getMyDiaries())
        .thenAnswer((_) async => throw Exception('서버 오류'));
    await pump(tester);

    when(() => service.getMyDiaries())
        .thenAnswer((_) async => [_diary('서울재즈')]);
    await tester.fling(
        find.text('err_fetch_data'.tr()), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(find.text('서울재즈'), findsOneWidget);
  });
}
