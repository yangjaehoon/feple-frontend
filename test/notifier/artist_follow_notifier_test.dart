import 'dart:async';

import 'package:feple/common/app_events.dart';
import 'package:feple/common/data/preference/app_preferences.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/follow_status.dart';
import 'package:feple/screen/main/tab/search/artist_page/artist_follow_notifier.dart';
import 'package:feple/service/artist_follow_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockArtistFollowService extends Mock implements ArtistFollowService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockArtistFollowService mockService;
  late ArtistFollowNotifier notifier;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
  });

  setUp(() {
    mockService = MockArtistFollowService();
    if (sl.isRegistered<ArtistFollowService>()) {
      sl.unregister<ArtistFollowService>();
    }
    sl.registerSingleton<ArtistFollowService>(mockService);
    notifier = ArtistFollowNotifier(artistId: 42, initialFollowerCount: 100);
  });

  tearDown(() {
    sl.unregister<ArtistFollowService>();
  });

  group('init', () {
    test('서비스 상태로 isFollowed, followCount 갱신', () async {
      when(() => mockService.getFollowStatus(42))
          .thenAnswer((_) async => FollowStatus(followed: true, followerCount: 150));

      await notifier.init();

      expect(notifier.isFollowed, true);
      expect(notifier.followCount, 150);
    });

    test('서비스 예외 시 상태 유지 (크래시 없음)', () async {
      when(() => mockService.getFollowStatus(42)).thenThrow(Exception('network'));

      await expectLater(notifier.init(), completes);

      expect(notifier.isFollowed, false);
      expect(notifier.followCount, 100);
    });
  });

  group('toggle', () {
    void stubStatus({required bool followed, int count = 100}) =>
        when(() => mockService.getFollowStatus(42)).thenAnswer(
            (_) async => FollowStatus(followed: followed, followerCount: count));

    test('팔로우 중이 아닐 때 follow() 호출, 상태 반영', () async {
      stubStatus(followed: false);
      await notifier.init();
      when(() => mockService.follow(42)).thenAnswer((_) async {});
      final before = AppEvents.artistFollowChanged.value;

      await notifier.toggle();

      expect(notifier.isFollowed, true);
      expect(notifier.followCount, 101);
      expect(notifier.isLoading, false);
      expect(AppEvents.artistFollowChanged.value, before + 1);
    });

    test('팔로우 중일 때 unfollow() 호출, 상태 반영', () async {
      stubStatus(followed: true);
      await notifier.init();
      when(() => mockService.unfollow(42)).thenAnswer((_) async {});

      await notifier.toggle();

      expect(notifier.isFollowed, false);
      expect(notifier.followCount, 99);
      expect(notifier.isLoading, false);
    });

    test('팔로워 수는 0 아래로 내려가지 않는다', () async {
      stubStatus(followed: true, count: 0);
      await notifier.init();
      when(() => mockService.unfollow(42)).thenAnswer((_) async {});

      await notifier.toggle();

      expect(notifier.followCount, 0);
    });

    test('isLoading 중 toggle 재호출 시 무시', () async {
      stubStatus(followed: false);
      await notifier.init();
      when(() => mockService.follow(42)).thenAnswer((_) async {});

      await Future.wait([notifier.toggle(), notifier.toggle()]);

      verify(() => mockService.follow(42)).called(1);
    });

    test('서비스 예외 시 이전 상태로 복구하고 이벤트를 보내지 않는다', () async {
      stubStatus(followed: false);
      await notifier.init();
      when(() => mockService.follow(42)).thenThrow(Exception('err'));
      final before = AppEvents.artistFollowChanged.value;

      await expectLater(notifier.toggle(), throwsException);

      expect(notifier.isLoading, false);
      expect(notifier.isFollowed, false);
      expect(notifier.followCount, 100);
      expect(AppEvents.artistFollowChanged.value, before);
    });

    test('실제 상태를 확인하기 전에 누르면 기다렸다가, 이미 팔로우 중이면 요청하지 않는다', () async {
      final status = Completer<FollowStatus>();
      when(() => mockService.getFollowStatus(42)).thenAnswer((_) => status.future);
      unawaited(notifier.init());

      final tapped = notifier.toggle();
      expect(notifier.isLoading, true);
      status.complete(FollowStatus(followed: true, followerCount: 150));
      await tapped;

      expect(notifier.isFollowed, true);
      expect(notifier.followCount, 150);
      verifyNever(() => mockService.follow(42));
      verify(() => mockService.getFollowStatus(42)).called(1);
    });

    test('첫 상태 확인이 실패했어도 누르면 다시 확인하고 팔로우한다', () async {
      when(() => mockService.getFollowStatus(42)).thenThrow(Exception('network'));
      await notifier.init();
      stubStatus(followed: false);
      when(() => mockService.follow(42)).thenAnswer((_) async {});

      await notifier.toggle();

      expect(notifier.isFollowed, true);
      verify(() => mockService.follow(42)).called(1);
    });

    test('팔로우 전에 출발한 상태 조회가 늦게 와도 결과를 되돌리지 않는다', () async {
      stubStatus(followed: false);
      await notifier.init();
      final old = Completer<FollowStatus>();
      when(() => mockService.getFollowStatus(42)).thenAnswer((_) => old.future);
      final refresh = notifier.init();
      when(() => mockService.follow(42)).thenAnswer((_) async {});

      await notifier.toggle();
      old.complete(FollowStatus(followed: false, followerCount: 100));
      await refresh;

      expect(notifier.isFollowed, true);
      expect(notifier.followCount, 101);
    });

    test('요청을 보내는 사이 로그아웃되면 이전 계정 상태로 되돌리지 않고 다시 확인한다', () async {
      notifier.updateUser(7);
      stubStatus(followed: true);
      await notifier.init();
      final sending = Completer<void>();
      when(() => mockService.unfollow(42)).thenAnswer((_) => sending.future);
      final toggled = expectLater(notifier.toggle(), throwsException);
      await pumpEventQueue();

      stubStatus(followed: false, count: 130);
      notifier.updateUser(null);
      sending.completeError(Exception('401'));
      await toggled;
      await pumpEventQueue();

      expect(notifier.isFollowed, false);
      expect(notifier.followCount, 130);
    });

    test('계정이 바뀌면 새 상태 조회가 실패해도 이전 계정의 팔로우 표시를 남기지 않는다', () async {
      notifier.updateUser(7);
      stubStatus(followed: true);
      await notifier.init();
      when(() => mockService.getFollowStatus(42)).thenThrow(Exception('network'));

      notifier.updateUser(null);
      await pumpEventQueue();

      expect(notifier.isFollowed, false);
    });

    test('계정이 바뀌면 팔로우 여부를 다시 확인한다', () async {
      notifier.updateUser(null);
      stubStatus(followed: false);
      await notifier.init();

      stubStatus(followed: true, count: 120);
      notifier.updateUser(7);
      await notifier.setFollowed(true);

      expect(notifier.isFollowed, true);
      expect(notifier.followCount, 120);
      verifyNever(() => mockService.follow(42));
    });
  });
}
