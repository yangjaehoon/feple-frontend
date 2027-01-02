import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/app_events.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/model/festival_preview.dart';
import 'package:feple/model/festival_preview_page.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/screen/onboarding/s_festival_pick.dart';
import 'package:feple/service/festival_interaction_service.dart';
import 'package:feple/service/festival_service.dart';
import 'package:feple/service/user_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockUserService extends Mock implements UserService {}
class MockFestivalService extends Mock implements FestivalService {}
class MockFestivalInteractionService extends Mock implements FestivalInteractionService {}
class MockUserProvider extends Mock implements UserProvider {}

FestivalPreview _festival({int id = 1, String title = '페스티벌'}) =>
    FestivalPreview(id: id, title: title, location: '서울', posterUrl: '', startDate: '2099-01-01');

Future<void> _pump(
  WidgetTester tester, {
  Future<void> Function(bool didLike)? onComplete,
  int? progressDotIndex,
  Size physicalSize = const Size(1080, 2400),
}) async {
  SharedPreferences.setMockInitialValues({});
  await EasyLocalization.ensureInitialized();
  tester.view.physicalSize = physicalSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final userProvider = MockUserProvider();
  when(() => userProvider.currentUserId).thenReturn(1);

  await tester.pumpWidget(
    EasyLocalization(
      supportedLocales: const [Locale('ko'), Locale('en')],
      startLocale: const Locale('ko'),
      fallbackLocale: const Locale('ko'),
      path: 'assets/translations',
      useOnlyLangCode: true,
      child: ChangeNotifierProvider<UserProvider>.value(
        value: userProvider,
        child: CustomThemeHolder(
        theme: CustomTheme.light,
        changeTheme: (_) {},
        child: MaterialApp(
          home: FestivalPickScreen(
            onComplete: onComplete ?? (_) async {},
            progressDotIndex: progressDotIndex,
          ),
        ),
      ),
      ),
    ),
  );
  await tester.pump();
  // 카드 포스터가 빈 URL이라 무한 shimmer가 뜬다 — pumpAndSettle 대신 고정 프레임만 진행.
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockFestivalService mockFestivalService;
  late MockFestivalInteractionService mockFestivalInteractionService;
  late MockUserService mockUserService;

  setUp(() {
    mockFestivalService = MockFestivalService();
    mockFestivalInteractionService = MockFestivalInteractionService();
    mockUserService = MockUserService();
    when(() => mockUserService.fetchLikedFestivals(any())).thenAnswer((_) async => []);
    if (sl.isRegistered<UserService>()) sl.unregister<UserService>();
    sl.registerSingleton<UserService>(mockUserService);
    if (sl.isRegistered<FestivalService>()) sl.unregister<FestivalService>();
    sl.registerSingleton<FestivalService>(mockFestivalService);
    if (sl.isRegistered<FestivalInteractionService>()) sl.unregister<FestivalInteractionService>();
    sl.registerSingleton<FestivalInteractionService>(mockFestivalInteractionService);
  });

  tearDown(() {
    if (sl.isRegistered<UserService>()) sl.unregister<UserService>();
    if (sl.isRegistered<FestivalService>()) sl.unregister<FestivalService>();
    if (sl.isRegistered<FestivalInteractionService>()) sl.unregister<FestivalInteractionService>();
  });

  group('FestivalPickScreen 독립 진입 (initialFestivals 없이 직접 조회)', () {
    testWidgets('목록을 직접 조회해 보여준다', (tester) async {
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async => FestivalPreviewPage(
            items: [_festival(title: '펜타포트')],
            hasMore: false,
          ));

      await _pump(tester);

      expect(find.text('펜타포트'), findsOneWidget);
      expect(find.byKey(const Key('onboardingProgressDots')), findsNothing);
    });

    testWidgets('progressDotIndex가 있으면 진행 도트를 보여준다', (tester) async {
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async => FestivalPreviewPage(
            items: [_festival(title: '펜타포트')],
            hasMore: false,
          ));

      await _pump(tester, progressDotIndex: 4);

      expect(find.byKey(const Key('onboardingProgressDots')), findsOneWidget);
    });

    testWidgets('조회 시 상한(upcomingFestivalsFetchSize)을 size로 전달한다', (tester) async {
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async => const FestivalPreviewPage(items: [], hasMore: false));

      await _pump(tester);

      verify(() => mockFestivalService.fetchPreviews(
            page: 0,
            size: upcomingFestivalsFetchSize,
            includeEnded: false,
          )).called(1);
    });

    testWidgets('빈 목록이면 안내 문구를 보여준다', (tester) async {
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async => const FestivalPreviewPage(items: [], hasMore: false));

      await _pump(tester);

      expect(find.text('no_upcoming_festivals'.tr()), findsOneWidget);
    });

    testWidgets('좁은 화면 폭에서도 그리드 카드가 넘치지 않는다', (tester) async {
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async => FestivalPreviewPage(
            items: [_festival(title: '펜타포트'), _festival(id: 2, title: '워터밤')],
            hasMore: false,
          ));

      await _pump(tester, physicalSize: const Size(390, 844));

      expect(tester.takeException(), isNull);
      expect(find.text('펜타포트'), findsOneWidget);
    });

    testWidgets('조회 실패 시 에러와 재시도 버튼을 보여준다', (tester) async {
      var callCount = 0;
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async {
        callCount++;
        if (callCount == 1) throw Exception('네트워크 오류');
        return FestivalPreviewPage(items: [_festival(title: '복구된페스티벌')], hasMore: false);
      });

      await _pump(tester);
      expect(find.text('onboarding_festival_pick_load_failed'.tr()), findsOneWidget);

      await tester.tap(find.byType(FilledButton).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('복구된페스티벌'), findsOneWidget);
    });

    testWidgets('선택 후 시작하면 좋아요 등록 후 onComplete가 호출된다', (tester) async {
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async => FestivalPreviewPage(
            items: [_festival(id: 3, title: '선택할페스티벌')],
            hasMore: false,
          ));
      when(() => mockFestivalInteractionService.like(3)).thenAnswer((_) async {});
      var completed = false;
      bool? didLikeArg;

      await _pump(
        tester,
        onComplete: (didLike) async {
          completed = true;
          didLikeArg = didLike;
        },
      );
      await tester.tap(find.text('선택할페스티벌'));
      await tester.pump();
      await tester.tap(find.text('onboarding_start'.tr()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      verify(() => mockFestivalInteractionService.like(3)).called(1);
      expect(completed, isTrue);
      expect(didLikeArg, isTrue);
    });

    testWidgets('아무것도 선택하지 않고 건너뛰면 onComplete에 didLike=false를 전달한다', (tester) async {
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async => FestivalPreviewPage(
            items: [_festival(title: '건너뛸페스티벌')],
            hasMore: false,
          ));
      bool? didLikeArg;

      await _pump(tester, onComplete: (didLike) async => didLikeArg = didLike);
      await tester.tap(find.text('onboarding_pick_skip'.tr()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      verifyNever(() => mockFestivalInteractionService.like(any()));
      expect(didLikeArg, isFalse);
    });
  });

  group('FestivalPickScreen 이미 찜한 페스티벌과 일부 실패', () {
    void stubFestivals(List<FestivalPreview> items) {
      when(() => mockFestivalService.fetchPreviews(
            page: any(named: 'page'),
            size: any(named: 'size'),
            includeEnded: any(named: 'includeEnded'),
          )).thenAnswer((_) async => FestivalPreviewPage(items: items, hasMore: false));
    }

    FestivalModel liked(int id) => FestivalModel(
          id: id,
          title: '찜한페스티벌',
          description: '',
          location: '서울',
          startDate: '2099-01-01',
          endDate: '2099-01-02',
          posterUrl: '',
        );

    testWidgets('이미 찜한 페스티벌은 표시하고 고를 수 없다', (tester) async {
      stubFestivals([_festival(id: 1, title: '찜한페스티벌'), _festival(id: 2, title: '새페스티벌')]);
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) async => [liked(1)]);

      await _pump(tester);
      expect(find.text('onboarding_already_liked'.tr()), findsOneWidget);

      await tester.tap(find.text('찜한페스티벌'));
      await tester.pump();
      expect(find.text('onboarding_pick_skip'.tr()), findsOneWidget);
    });

    testWidgets('찜한 목록이 늦게 와도 그사이 고른 찜한 페스티벌은 선택에서 뺀다', (tester) async {
      stubFestivals([_festival(id: 1, title: '찜한페스티벌')]);
      final pending = Completer<List<FestivalModel>>();
      when(() => mockUserService.fetchLikedFestivals(1)).thenAnswer((_) => pending.future);

      await _pump(tester);
      await tester.tap(find.text('찜한페스티벌'));
      await tester.pump();
      expect(find.text('onboarding_start'.tr()), findsOneWidget);

      pending.complete([liked(1)]);
      await tester.pump();
      await tester.pump();
      expect(find.text('onboarding_pick_skip'.tr()), findsOneWidget);
    });

    testWidgets('일부만 성공해도 바로 알리고, 나머지 선택을 풀고 끝내면 didLike=true를 전달한다', (tester) async {
      stubFestivals([_festival(id: 1, title: '성공'), _festival(id: 2, title: '실패')]);
      when(() => mockFestivalInteractionService.like(1)).thenAnswer((_) async {});
      when(() => mockFestivalInteractionService.like(2)).thenThrow(Exception('네트워크 오류'));
      bool? didLikeArg;
      final eventsBefore = AppEvents.festivalLikeChanged.value;

      await _pump(tester, onComplete: (didLike) async => didLikeArg = didLike);
      await tester.tap(find.text('성공'));
      await tester.pump();
      await tester.tap(find.text('실패'));
      await tester.pump();
      await tester.tap(find.text('onboarding_start'.tr()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(AppEvents.festivalLikeChanged.value, eventsBefore + 1);
      expect(didLikeArg, isNull);

      ScaffoldMessenger.of(
        tester.element(find.text('onboarding_festival_like_failed'.tr())),
      ).removeCurrentSnackBar();
      await tester.pump();
      await tester.tap(find.text('실패'));
      await tester.pump();
      await tester.tap(find.text('onboarding_pick_skip'.tr()));
      await tester.pump();

      expect(didLikeArg, isTrue);
    });

    testWidgets('등록 중에는 선택을 바꿀 수 없다', (tester) async {
      stubFestivals([_festival(id: 1, title: '첫째'), _festival(id: 2, title: '둘째')]);
      final pending = Completer<void>();
      when(() => mockFestivalInteractionService.like(1)).thenAnswer((_) => pending.future);

      await _pump(tester);
      await tester.tap(find.text('첫째'));
      await tester.pump();
      await tester.tap(find.text('onboarding_start'.tr()));
      await tester.pump();
      await tester.tap(find.text('둘째'));
      await tester.pump();

      expect(find.text('onboarding_festival_pick_selected'.tr(args: ['1'])), findsOneWidget);
      pending.complete();
      await tester.pump();
    });
  });
}
