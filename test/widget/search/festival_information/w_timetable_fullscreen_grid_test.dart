import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/data/preference/prefs.dart';
import 'package:feple/common/data/preference/app_preferences.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/model/my_timetable_entry.dart';
import 'package:feple/model/timetable_entry.dart';
import 'package:feple/screen/main/tab/search/festival_information/w_timetable_fullscreen_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

TimetableEntry _entry({
  int id = 1,
  String stageName = 'StageA',
  int stageOrder = 0,
  String artistName = '아티스트',
  String startTime = '12:00',
  String endTime = '13:00',
}) =>
    TimetableEntry(
      id: id,
      stageName: stageName,
      stageOrder: stageOrder,
      artistName: artistName,
      festivalDate: '2099-08-01',
      startTime: startTime,
      endTime: endTime,
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
    await EasyLocalization.ensureInitialized();
  });

  setUp(() async {
    await Prefs.showCurrentTimeLine.set(false);
  });

  Future<void> pump(
    WidgetTester tester, {
    required TimetableRange range,
    List<MyTimetableEntry> userEntries = const [],
    Set<String> followedNames = const {},
    String? selectedDate = '2099-08-01',
    void Function(String stage, String startTime)? onTapGrid,
    void Function(MyTimetableEntry entry)? onTapMyTimetableEntry,
  }) async {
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
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 700,
                height: 500,
                child: TimetableFullscreenGrid(
                  range: range,
                  userEntries: userEntries,
                  followedNames: followedNames,
                  selectedDate: selectedDate,
                  onTapGrid: onTapGrid ?? (_, _) {},
                  onTapMyTimetableEntry: onTapMyTimetableEntry ?? (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('TimetableFullscreenGrid 렌더링', () {
    testWidgets('공식 라인업 항목의 아티스트명을 보여준다', (tester) async {
      final range = TimetableRange(
        filtered: [_entry(artistName: '헤드라이너')],
        stages: const ['StageA'],
        startHour: 12,
        endHour: 14,
      );

      await pump(tester, range: range);

      expect(find.text('헤드라이너'), findsOneWidget);
    });

    testWidgets('운영 항목은 모든 스테이지 열에 표시된다', (tester) async {
      final range = TimetableRange(
        filtered: [
          _entry(
              stageName: TimetableEntry.opsStageName,
              artistName: '점심시간',
              startTime: '12:00',
              endTime: '12:30'),
        ],
        stages: const ['StageA', 'StageB'],
        startHour: 12,
        endHour: 14,
      );

      await pump(tester, range: range);

      expect(find.text('점심시간'), findsNWidgets(2));
    });

    testWidgets('내 일정 항목의 라벨을 보여준다', (tester) async {
      final range = TimetableRange(
        filtered: const [],
        stages: const ['StageA'],
        startHour: 12,
        endHour: 14,
      );
      final userEntry = MyTimetableEntry(
        id: 'u1',
        stageName: 'StageA',
        label: '내 일정',
        startTime: '12:30',
        endTime: '13:00',
        colorValue: 0xFF00FF00,
      );

      await pump(tester, range: range, userEntries: [userEntry]);

      expect(find.text('내 일정'), findsOneWidget);
    });
  });

  group('TimetableFullscreenGrid 좁은 칸', () {
    // 폰에서 스테이지가 여러 개일 때와 같은 폭(칸당 약 100)
    const stages = ['StageA', 'StageB', 'StageC', 'StageD', 'StageE', 'StageF'];

    testWidgets('시각에 밀려 아티스트 이름이 사라지지 않는다', (tester) async {
      await pump(
        tester,
        range: TimetableRange(
          filtered: [_entry(artistName: '극동아시아타이거즈')],
          stages: stages,
          startHour: 12,
          endHour: 16,
        ),
      );

      expect(tester.getSize(find.text('극동아시아타이거즈')).width, greaterThan(60));
      expect(tester.takeException(), isNull);
    });

    testWidgets('짧은 공연도 시작 시각과 이름을 함께 보여준다', (tester) async {
      await pump(
        tester,
        range: TimetableRange(
          filtered: [_entry(artistName: '신인', endTime: '12:30')],
          stages: stages,
          startHour: 12,
          endHour: 24,
        ),
      );

      expect(find.text('신인'), findsOneWidget);
      expect(find.text('12:00'), findsNWidgets(2)); // 시간축 + 카드
      expect(tester.takeException(), isNull);
    });

    testWidgets('공연과 겹쳐 좁아진 내 일정 카드의 글자가 넘치지 않는다', (tester) async {
      await pump(
        tester,
        range: TimetableRange(
          filtered: [_entry()],
          stages: stages,
          startHour: 12,
          endHour: 24,
        ),
        userEntries: [
          MyTimetableEntry(
            id: '1',
            stageName: 'StageA',
            label: '내 일정',
            startTime: '12:10',
            endTime: '13:10',
            colorValue: 0xFF000000,
          ),
        ],
      );

      expect(find.text('내 일정'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('TimetableFullscreenGrid 배치', () {
    testWidgets('공연 없이 운영 항목만 있는 날도 카드가 보이고, 탭해도 오류가 없다', (tester) async {
      var tapped = false;
      await pump(
        tester,
        range: computeTimetableRange([
          _entry(stageName: TimetableEntry.opsStageName, artistName: '게이트 오픈'),
        ], '2099-08-01'),
        onTapGrid: (_, _) => tapped = true,
      );

      expect(tester.getSize(find.text('게이트 오픈')).width, greaterThan(0));
      expect(find.text('게이트 오픈').hitTestable(), findsOneWidget);
      await tester.tap(find.text('게이트 오픈'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tapped, false);
    });

    testWidgets('자정을 넘기는 내 일정 카드는 소요 시간만큼의 높이로 그린다', (tester) async {
      MyTimetableEntry mine(String id, String start, String end) =>
          MyTimetableEntry(
            id: id,
            stageName: 'StageA',
            label: id,
            startTime: start,
            endTime: end,
            colorValue: 0xFF000000,
          );
      double heightOf(String label) => tester
          .getSize(find
              .ancestor(of: find.text(label), matching: find.byType(Container))
              .first)
          .height;

      await pump(
        tester,
        range: TimetableRange(
          filtered: [_entry(startTime: '20:00', endTime: '21:00')],
          stages: const ['StageA'],
          startHour: 20,
          endHour: 26,
        ),
        userEntries: [mine('저녁', '21:30', '22:30'), mine('심야', '23:20', '00:20')],
      );

      expect(heightOf('심야'), moreOrLessEquals(heightOf('저녁')));
    });
  });

  group('TimetableFullscreenGrid 탭', () {
    testWidgets('그리드를 탭하면 스테이지와 시각으로 onTapGrid가 호출된다', (tester) async {
      String? tappedStage;
      String? tappedTime;
      final range = TimetableRange(
        filtered: const [],
        stages: const ['StageA'],
        startHour: 12,
        endHour: 14,
      );

      await pump(
        tester,
        range: range,
        onTapGrid: (stage, time) {
          tappedStage = stage;
          tappedTime = time;
        },
      );

      final gestureDetector = find.descendant(
        of: find.byType(TimetableFullscreenGrid),
        matching: find.byType(GestureDetector),
      );
      await tester.tap(gestureDetector);
      await tester.pump();

      expect(tappedStage, 'StageA');
      expect(tappedTime, isNotNull);
    });

    testWidgets('자정 넘김 그리드를 탭해도 24시 미만의 유효한 시각을 넘긴다', (tester) async {
      String? tappedTime;
      // startHour 23 + 중앙 탭(약 +4h) = 27시 → % 24 = 03:00 이어야 한다
      final range = TimetableRange(
        filtered: const [],
        stages: const ['StageA'],
        startHour: 23,
        endHour: 31,
      );

      await pump(tester, range: range, onTapGrid: (_, time) => tappedTime = time);

      await tester.tap(find.descendant(
        of: find.byType(TimetableFullscreenGrid),
        matching: find.byType(GestureDetector),
      ));
      await tester.pump();

      expect(tappedTime, isNotNull);
      final hour = int.parse(tappedTime!.split(':')[0]);
      expect(hour, inInclusiveRange(0, 23));
    });

    testWidgets('내 일정 카드를 탭하면 onTapMyTimetableEntry가 호출된다', (tester) async {
      MyTimetableEntry? tapped;
      final range = TimetableRange(
        filtered: const [],
        stages: const ['StageA'],
        startHour: 12,
        endHour: 14,
      );
      final userEntry = MyTimetableEntry(
        id: 'u1',
        stageName: 'StageA',
        label: '내 일정',
        startTime: '12:30',
        endTime: '13:00',
        colorValue: 0xFF00FF00,
      );

      await pump(
        tester,
        range: range,
        userEntries: [userEntry],
        onTapMyTimetableEntry: (entry) => tapped = entry,
      );

      await tester.tap(find.text('내 일정'));
      await tester.pump();

      expect(tapped?.id, 'u1');
    });
  });
}
