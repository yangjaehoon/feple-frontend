import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/app_events.dart';
import 'package:feple/common/data/preference/app_preferences.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/widget/w_error_state.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/certification_model.dart';
import 'package:feple/model/festival_diary_model.dart';
import 'package:feple/model/song_request_model.dart';
import 'package:feple/model/user_model.dart';
import 'package:feple/model/user_stats_model.dart';
import 'package:feple/provider/user_provider.dart';
import 'package:feple/screen/main/tab/my_page/f_mypage.dart';
import 'package:feple/screen/main/tab/my_page/s_certification_list.dart';
import 'package:feple/screen/main/tab/my_page/w_guest_my_page.dart';
import 'package:feple/screen/main/tab/my_page/w_festival_certification.dart';
import 'package:feple/screen/main/tab/my_page/w_festival_diary.dart';
import 'package:feple/screen/main/tab/my_page/w_my_post_comment.dart';
import 'package:feple/screen/main/tab/my_page/w_my_song_requests.dart';
import 'package:feple/screen/main/tab/my_page/w_profile.dart';
import 'package:feple/screen/notification/notification_count_notifier.dart';
import 'package:feple/screen/settings/s_settings.dart';
import 'package:feple/service/certification_service.dart';
import 'package:feple/service/festival_diary_service.dart';
import 'package:feple/service/notification_countable.dart';
import 'package:feple/service/song_request_service.dart';
import 'package:feple/service/user_activity_service.dart';
import 'package:feple/service/user_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockUserService extends Mock implements UserService {}
class MockUserActivityService extends Mock implements UserActivityService {}
class MockCertificationService extends Mock implements CertificationService {}
class MockFestivalDiaryService extends Mock implements FestivalDiaryService {}
class MockSongRequestService extends Mock implements SongRequestService {}
class MockNotificationCountable extends Mock implements NotificationCountable {}

const _packageInfoChannel = MethodChannel('dev.fluttercommunity.plus/package_info');

void _setUpPackageInfoMock() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_packageInfoChannel, (call) async {
    if (call.method == 'getAll') {
      return <String, dynamic>{
        'appName': 'feple',
        'packageName': 'com.example.feple',
        'version': '1.2.3',
        'buildNumber': '42',
        'buildSignature': '',
        'installerStore': null,
      };
    }
    return null;
  });
}

AppUser _user({int id = 1, String nickname = '테스터'}) =>
    AppUser(id: id, nickname: nickname);

UserStats _stats() => const UserStats(
      postCount: 1,
      commentCount: 2,
      certificationCount: 3,
      scrapCount: 4,
      likedPostCount: 5,
    );

void _setupSecureStorageMock() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async => null,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
  });

  late MockUserService mockUserService;
  late MockUserActivityService mockUserActivityService;
  late MockCertificationService mockCertService;
  late MockFestivalDiaryService mockDiaryService;
  late MockSongRequestService mockSongRequestService;
  late MockNotificationCountable mockNotificationCountable;

  setUp(() {
    _setUpPackageInfoMock();
    mockUserService = MockUserService();
    mockUserActivityService = MockUserActivityService();
    mockCertService = MockCertificationService();
    mockDiaryService = MockFestivalDiaryService();
    mockSongRequestService = MockSongRequestService();
    mockNotificationCountable = MockNotificationCountable();
    _setupSecureStorageMock();

    if (sl.isRegistered<UserActivityService>()) {
      sl.unregister<UserActivityService>();
    }
    sl.registerSingleton<UserActivityService>(mockUserActivityService);
    if (sl.isRegistered<CertificationService>()) {
      sl.unregister<CertificationService>();
    }
    sl.registerSingleton<CertificationService>(mockCertService);
    if (sl.isRegistered<FestivalDiaryService>()) {
      sl.unregister<FestivalDiaryService>();
    }
    sl.registerSingleton<FestivalDiaryService>(mockDiaryService);
    if (sl.isRegistered<SongRequestService>()) {
      sl.unregister<SongRequestService>();
    }
    sl.registerSingleton<SongRequestService>(mockSongRequestService);
    if (sl.isRegistered<NotificationCountable>()) {
      sl.unregister<NotificationCountable>();
    }
    sl.registerSingleton<NotificationCountable>(mockNotificationCountable);
    if (sl.isRegistered<NotificationCountNotifier>()) {
      sl.unregister<NotificationCountNotifier>();
    }
    sl.registerFactory<NotificationCountNotifier>(() => NotificationCountNotifier());
    when(() => mockNotificationCountable.getUnreadCount()).thenAnswer((_) async => 0);

    when(() => mockUserActivityService.fetchStats(1))
        .thenAnswer((_) async => _stats());
    when(() => mockCertService.getMyCertifications())
        .thenAnswer((_) async => <CertificationModel>[]);
    when(() => mockDiaryService.getMyDiaries())
        .thenAnswer((_) async => <FestivalDiaryModel>[]);
    when(() => mockSongRequestService.fetchAllMyRequests(1))
        .thenAnswer((_) async => <SongRequestModel>[]);
  });

  tearDown(() {
    if (sl.isRegistered<UserActivityService>()) {
      sl.unregister<UserActivityService>();
    }
    if (sl.isRegistered<CertificationService>()) {
      sl.unregister<CertificationService>();
    }
    if (sl.isRegistered<FestivalDiaryService>()) {
      sl.unregister<FestivalDiaryService>();
    }
    if (sl.isRegistered<SongRequestService>()) {
      sl.unregister<SongRequestService>();
    }
    if (sl.isRegistered<NotificationCountable>()) {
      sl.unregister<NotificationCountable>();
    }
    if (sl.isRegistered<NotificationCountNotifier>()) {
      sl.unregister<NotificationCountNotifier>();
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      null,
    );
  });

  Future<UserProvider> pump(WidgetTester tester, {bool withUser = true}) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = UserProvider(mockUserService);
    if (withUser) {
      when(() => mockUserService.fetchMyProfile(1)).thenAnswer((_) async => _user());
      await provider.fetchUser(1);
    }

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
          child: ChangeNotifierProvider<UserProvider>.value(
            value: provider,
            child: const MaterialApp(home: Scaffold(body: MyPageFragment())),
          ),
        ),
      ),
    );
    await tester.pump();
    return provider;
  }

  group('MyPageFragment 게스트', () {
    testWidgets('비로그인이면 로그인 유도 카드와 공지/문의/약관/방침 항목을 보여준다', (tester) async {
      await pump(tester, withUser: false);
      await tester.pump();

      expect(find.byType(GuestMyPageView), findsOneWidget);
      expect(find.byType(ProfileWidget), findsNothing);
      // 공지·고객센터·이용약관·개인정보처리방침 (아이콘으로 검증 — 번역 로드 타이밍 무관)
      expect(find.byIcon(Icons.campaign_outlined), findsOneWidget);
      expect(find.byIcon(Icons.headset_mic_rounded), findsOneWidget);
      expect(find.byIcon(Icons.description_outlined), findsOneWidget);
      expect(find.byIcon(Icons.privacy_tip_rounded), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget); // 로그인 유도 카드의 버튼
      // 게스트에겐 설정(계정 전용) 버튼을 숨긴다
      expect(find.byIcon(Icons.settings_rounded), findsNothing);
    });
  });

  group('MyPageFragment 렌더링', () {
    testWidgets('로그인 유저가 있으면 프로필/통계/인증/신청곡 섹션을 모두 보여준다', (tester) async {
      await pump(tester);
      await tester.pump();

      expect(find.byType(ProfileWidget), findsOneWidget);
      expect(find.byType(MyPostCommentView), findsOneWidget);
      expect(find.byType(FestivalCertificationWidget), findsOneWidget);
      expect(find.byType(FestivalDiaryWidget), findsOneWidget);
      expect(find.byType(MySongRequestsView), findsOneWidget);
      expect(find.text('테스터'), findsOneWidget);
    });
  });

  group('MyPageFragment 설정', () {
    testWidgets('설정 버튼을 탭하면 설정 화면으로 이동한다', (tester) async {
      await pump(tester);
      await tester.pump();

      await tester.tap(find.byTooltip('settings'.tr()));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsOneWidget);
    });
  });

  group('MyPageFragment 새로고침', () {
    Future<void> pullToRefresh(WidgetTester tester) async {
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pump();
    }

    void verifyAllSectionsFetchedOnce() {
      verify(() => mockUserActivityService.fetchStats(1)).called(1);
      verify(() => mockCertService.getMyCertifications()).called(1);
      verify(() => mockDiaryService.getMyDiaries()).called(1);
      verify(() => mockSongRequestService.fetchAllMyRequests(1)).called(1);
    }

    testWidgets('pull-to-refresh 시 통계/인증/신청곡을 모두 다시 불러온다', (tester) async {
      await pump(tester);
      await tester.pump();

      clearInteractions(mockUserActivityService);
      clearInteractions(mockCertService);
      clearInteractions(mockDiaryService);
      clearInteractions(mockSongRequestService);

      await pullToRefresh(tester);

      verifyAllSectionsFetchedOnce();
    });

    testWidgets('처음 열 때 캐시로 채운 뒤 서버에서 한 번 더 읽는다', (tester) async {
      final forced = <bool>[];
      when(() => mockCertService.getMyCertifications()).thenAnswer((_) async {
        forced.add(isForcedRefreshZone);
        return <CertificationModel>[];
      });

      await pump(tester);
      await tester.pump();

      expect(forced, [false, true]);
    });

    for (final (name, signal) in [
      ('앱으로 돌아오면', AppEvents.appResumed),
      ('마이페이지 탭에 들어오면', AppEvents.myPageOpened),
    ]) {
      testWidgets('$name 모든 섹션을 서버에서 다시 읽고 실패해도 알리지 않는다',
          (tester) async {
        await pump(tester);
        await tester.pump();
        clearInteractions(mockUserActivityService);
        clearInteractions(mockCertService);
        clearInteractions(mockDiaryService);
        clearInteractions(mockSongRequestService);
        when(() => mockUserService.fetchMyProfile(1))
            .thenThrow(Exception('서버 오류'));

        signal.value++;
        await tester.pump();
        await tester.pump();

        verifyAllSectionsFetchedOnce();
        expect(find.text('refresh_failed'.tr()), findsNothing);
      });
    }

    testWidgets('새로고침 중이거나 실패해도 보던 내용을 유지한다', (tester) async {
      await pump(tester);
      await tester.pump();
      expect(find.text('posts'.tr()), findsOneWidget);
      final slowStats = Completer<UserStats>();
      when(() => mockUserActivityService.fetchStats(1))
          .thenAnswer((_) => slowStats.future);
      when(() => mockCertService.getMyCertifications())
          .thenThrow(Exception('서버 오류'));

      AppEvents.appResumed.value++;
      await tester.pump();
      expect(find.text('posts'.tr()), findsOneWidget);
      expect(find.text('cert_no_history'.tr()), findsOneWidget);

      slowStats.completeError(Exception('서버 오류'));
      await tester.pump();
      expect(find.text('posts'.tr()), findsOneWidget);
      expect(find.byType(ErrorState), findsNothing);
    });

    testWidgets('겹친 새로고침 중 나중 것이 실패해도 먼저 것의 결과를 반영한다',
        (tester) async {
      await pump(tester);
      await tester.pump();
      final first = Completer<UserStats>();
      when(() => mockUserActivityService.fetchStats(1))
          .thenAnswer((_) => first.future);
      AppEvents.appResumed.value++;
      when(() => mockUserActivityService.fetchStats(1))
          .thenThrow(Exception('서버 오류'));
      AppEvents.appResumed.value++;
      await tester.pump();

      first.complete(const UserStats(
        postCount: 77,
        commentCount: 2,
        certificationCount: 3,
        scrapCount: 4,
        likedPostCount: 5,
      ));
      await tester.pump();

      expect(find.text('77'), findsOneWidget);
    });

    testWidgets('당겨서 새로고침이 일부라도 실패하면 한 번 알린다', (tester) async {
      await pump(tester);
      await tester.pump();
      when(() => mockCertService.getMyCertifications())
          .thenThrow(Exception('서버 오류'));
      when(() => mockDiaryService.getMyDiaries())
          .thenThrow(Exception('서버 오류'));

      await pullToRefresh(tester);

      expect(find.text('refresh_failed'.tr()), findsOneWidget);
    });

    testWidgets('인증 목록에서 돌아오면 통계도 다시 읽는다', (tester) async {
      await pump(tester);
      await tester.pump();
      await tester.tap(find.text('see_all'.tr()).first);
      await tester.pumpAndSettle();
      expect(find.byType(CertificationListScreen), findsOneWidget);
      clearInteractions(mockUserActivityService);

      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      verify(() => mockUserActivityService.fetchStats(1)).called(1);
    });

    testWidgets('전체보기를 빠르게 두 번 눌러도 화면은 하나만 열린다', (tester) async {
      await pump(tester);
      await tester.pump();

      final seeAll = find.text('see_all'.tr()).first;
      await tester.tap(seeAll);
      await tester.tap(seeAll, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(
        find.byType(CertificationListScreen, skipOffstage: false),
        findsOneWidget,
      );
    });
  });
}
