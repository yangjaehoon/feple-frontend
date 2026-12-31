import 'dart:async';

import 'package:feple/common/data/preference/app_preferences.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/model/festival_rating_summary.dart';
import 'package:feple/model/my_certification_status.dart';
import 'package:feple/model/certification_model.dart';
import 'package:feple/model/ticket_link.dart';
import 'package:feple/screen/main/tab/search/festival_information/festival_poster_notifier.dart';
import 'package:feple/service/certification_service.dart';
import 'package:feple/service/festival_detail_service.dart';
import 'package:feple/service/festival_interaction_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockCertificationService extends Mock implements CertificationService {}
class MockFestivalInteractionService extends Mock implements FestivalInteractionService {}
class MockFestivalDetailService extends Mock implements FestivalDetailService {}

FestivalModel _testPoster(int id, {String title = '펜타포트', int attendingCount = 0}) =>
    FestivalModel(
      id: id,
      title: title,
      description: '',
      location: '인천 송도달빛축제공원',
      startDate: '2099-08-01',
      endDate: '2099-08-03',
      posterUrl: '',
      attendingCount: attendingCount,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockCertificationService mockCertService;
  late MockFestivalInteractionService mockFestivalInteractionService;
  late MockFestivalDetailService mockDetailService;
  final errors = <String>[];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.init();
  });

  setUp(() {
    errors.clear();
    mockCertService = MockCertificationService();
    mockFestivalInteractionService = MockFestivalInteractionService();
    mockDetailService = MockFestivalDetailService();
  });

  FestivalPosterNotifier make(int festivalId, {FestivalModel? poster, int? userId = 1}) =>
      FestivalPosterNotifier(
        poster: poster ?? _testPoster(festivalId),
        certService: mockCertService,
        festivalService: mockFestivalInteractionService,
        detailService: mockDetailService,
        userId: userId,
        onError: errors.add,
      );

  void stubMember({
    bool liked = false,
    bool attending = false,
    MyCertificationStatus cert = MyCertificationStatus.none,
  }) {
    when(() => mockFestivalInteractionService.isLiked(5))
        .thenAnswer((_) async => liked);
    when(() => mockFestivalInteractionService.isAttending(5))
        .thenAnswer((_) async => attending);
    when(() => mockCertService.getMyCertificationStatus(5))
        .thenAnswer((_) async => cert);
  }

  group('게스트로 연 뒤 로그인', () {
    test('이미 좋아요·참석한 페스티벌이면 토글 요청을 보내지 않고 켜진 상태로 둔다', () async {
      stubMember(liked: true, attending: true);
      final notifier =
          make(5, userId: null, poster: _testPoster(5, attendingCount: 3));

      final updating = notifier.updateUser(1);
      await Future.wait([notifier.toggleLike(), notifier.toggleAttending()]);
      await updating;

      expect(notifier.liked, true);
      expect(notifier.attending, true);
      expect(notifier.attendingCount, 3);
      verifyNever(() => mockFestivalInteractionService.toggleLike(any()));
      verifyNever(() => mockFestivalInteractionService.toggleAttending(any()));
      // 진행 중이던 조회를 함께 기다린다
      verify(() => mockFestivalInteractionService.isLiked(5)).called(1);
    });

    test('로그인하는 사이 내 상태가 먼저 도착해도, 누를 때 원한 상태와 같으면 요청하지 않는다', () async {
      stubMember(liked: true, attending: true);
      final notifier = make(5, userId: null);
      final wantLiked = !notifier.liked;
      final wantAttending = !notifier.attending;

      await notifier.updateUser(1);
      await notifier.setLiked(wantLiked);
      await notifier.setAttending(wantAttending);

      expect(notifier.liked, true);
      expect(notifier.attending, true);
      verifyNever(() => mockFestivalInteractionService.toggleLike(any()));
      verifyNever(() => mockFestivalInteractionService.toggleAttending(any()));
    });

    test('좋아요하지 않은 페스티벌이면 좋아요한다', () async {
      stubMember();
      when(() => mockFestivalInteractionService.toggleLike(5))
          .thenAnswer((_) async {});
      final notifier = make(5, userId: null);

      unawaited(notifier.updateUser(1));
      await notifier.toggleLike();

      expect(notifier.liked, true);
      verify(() => mockFestivalInteractionService.toggleLike(5)).called(1);
    });

    test('내 인증 상태를 불러오고, 로그아웃하면 비운다', () async {
      stubMember(
        liked: true,
        cert: const MyCertificationStatus(
            status: CertStatus.approved, certId: 3, myRating: 5),
      );
      final notifier = make(5, userId: null);

      await notifier.updateUser(1);
      expect(notifier.isCertified, true);
      expect(notifier.myRating, 5);

      await notifier.updateUser(null);
      expect(notifier.isCertified, false);
      expect(notifier.myRating, isNull);
      expect(notifier.liked, false);
    });
  });

  group('loadMyCertificationStatus', () {
    test('해당 페스티벌에 APPROVED 인증 있으면 isCertified true', () async {
      when(() => mockCertService.getMyCertificationStatus(5)).thenAnswer((_) async =>
          MyCertificationStatus(status: CertStatus.approved, certId: 1, myRating: null, myReview: null));

      final notifier = make(5);
      await notifier.loadMyCertificationStatus();

      expect(notifier.isCertified, true);
      expect(notifier.isPending, false);
    });

    test('해당 페스티벌에 PENDING 인증 있으면 isPending true', () async {
      when(() => mockCertService.getMyCertificationStatus(5)).thenAnswer((_) async =>
          MyCertificationStatus(status: CertStatus.pending, certId: null, myRating: null, myReview: null));

      final notifier = make(5);
      await notifier.loadMyCertificationStatus();

      expect(notifier.isCertified, false);
      expect(notifier.isPending, true);
    });

    test('인증 없으면 둘 다 false', () async {
      when(() => mockCertService.getMyCertificationStatus(5)).thenAnswer((_) async =>
          MyCertificationStatus(status: null, certId: null, myRating: null, myReview: null));

      final notifier = make(5);
      await notifier.loadMyCertificationStatus();

      expect(notifier.isCertified, false);
      expect(notifier.isPending, false);
    });

    test('REJECTED 인증이면 둘 다 false', () async {
      when(() => mockCertService.getMyCertificationStatus(5)).thenAnswer((_) async =>
          MyCertificationStatus(status: CertStatus.rejected, certId: null, myRating: null, myReview: null));

      final notifier = make(5);
      await notifier.loadMyCertificationStatus();

      expect(notifier.isCertified, false);
      expect(notifier.isPending, false);
    });

    test('서비스 예외 시 크래시 없이 기본값 유지', () async {
      when(() => mockCertService.getMyCertificationStatus(5)).thenThrow(Exception('err'));

      final notifier = make(5);
      await expectLater(notifier.loadMyCertificationStatus(), completes);

      expect(notifier.isCertified, false);
      expect(notifier.isPending, false);
    });

    test('인증 없는 경우 isCertified false, isPending false', () async {
      when(() => mockCertService.getMyCertificationStatus(5)).thenAnswer((_) async =>
          MyCertificationStatus(status: null, certId: null, myRating: null, myReview: null));

      final notifier = make(5);
      await notifier.loadMyCertificationStatus();

      expect(notifier.isCertified, false);
      expect(notifier.isPending, false);
    });

    test('APPROVED 상태에서 isCertified true, isPending false 동시 검증', () async {
      when(() => mockCertService.getMyCertificationStatus(5)).thenAnswer((_) async =>
          MyCertificationStatus(status: CertStatus.approved, certId: 1, myRating: 4, myReview: '좋아요'));

      final notifier = make(5);
      await notifier.loadMyCertificationStatus();

      expect(notifier.isCertified, true);
      expect(notifier.isPending, false);
      expect(notifier.certId, 1);
      expect(notifier.myRating, 4);
      verify(() => mockCertService.getMyCertificationStatus(5)).called(1);
    });
  });

  group('loadLikeState', () {
    test('서비스가 true 반환 시 liked true', () async {
      when(() => mockFestivalInteractionService.isLiked(5)).thenAnswer((_) async => true);

      final notifier = make(5);
      await notifier.loadLikeState();

      expect(notifier.liked, true);
    });

    test('서비스가 false 반환 시 liked false', () async {
      when(() => mockFestivalInteractionService.isLiked(5)).thenAnswer((_) async => false);

      final notifier = make(5);
      await notifier.loadLikeState();

      expect(notifier.liked, false);
    });

    test('서비스 예외 시 liked 기본값 false 유지', () async {
      when(() => mockFestivalInteractionService.isLiked(5)).thenThrow(Exception('err'));

      final notifier = make(5);
      await expectLater(notifier.loadLikeState(), completes);

      expect(notifier.liked, false);
    });
  });

  group('updatePoster', () {
    test('poster와 참석 인원을 새로 조회한 값으로 바꾼다', () {
      final notifier = make(5,
          poster: _testPoster(5, title: '캐시된 옛날 제목', attendingCount: 1));

      notifier.updatePoster(
          _testPoster(5, title: '펜타포트 2026 최신판', attendingCount: 7));

      expect(notifier.poster.title, '펜타포트 2026 최신판');
      expect(notifier.attendingCount, 7);
    });

    test('조회하는 사이 참석을 토글했으면 바꾼 인원을 유지하고, 새로고침 후엔 다시 받는다', () async {
      stubMember();
      when(() => mockFestivalInteractionService.toggleAttending(5))
          .thenAnswer((_) async {});
      when(() => mockCertService.getFestivalRating(5)).thenAnswer((_) async =>
          const FestivalRatingSummary(averageRating: 0, ratingCount: 0));
      when(() => mockDetailService.fetchTicketLinks(5)).thenAnswer((_) async => []);
      final notifier = make(5, poster: _testPoster(5, attendingCount: 3));
      await notifier.toggleAttending();

      notifier.updatePoster(_testPoster(5, attendingCount: 3));
      expect(notifier.attendingCount, 4);

      await notifier.refresh();
      notifier.updatePoster(_testPoster(5, attendingCount: 9));
      expect(notifier.attendingCount, 9);
    });
  });

  group('loadTicketLinks', () {
    test('서비스가 링크 목록을 반환하면 ticketLinks에 반영', () async {
      when(() => mockDetailService.fetchTicketLinks(5)).thenAnswer((_) async => [
            TicketLink(label: '인터파크', url: 'https://tickets.interpark.com/example'),
          ]);

      final notifier = make(5);
      await notifier.loadTicketLinks();

      expect(notifier.ticketLinks, hasLength(1));
      expect(notifier.ticketLinks.first.label, '인터파크');
    });

    test('서비스 예외 시 크래시 없이 빈 목록 유지 (hasInitError 미설정)', () async {
      when(() => mockDetailService.fetchTicketLinks(5)).thenThrow(Exception('err'));

      final notifier = make(5);
      await expectLater(notifier.loadTicketLinks(), completes);

      expect(notifier.ticketLinks, isEmpty);
      expect(notifier.hasInitError, false);
    });
  });

  group('toggleLike', () {
    test('liked false → true로 전환', () async {
      when(() => mockFestivalInteractionService.toggleLike(5)).thenAnswer((_) async {});

      stubMember();
      final notifier = make(5);
      await notifier.toggleLike();

      expect(notifier.liked, true);
    });

    test('liked true → false로 전환', () async {
      when(() => mockFestivalInteractionService.toggleLike(5)).thenAnswer((_) async {});

      stubMember(liked: true);
      final notifier = make(5);
      await notifier.loadLikeState();
      await notifier.toggleLike();

      expect(notifier.liked, false);
    });

    test('서비스 예외 시 liked 상태 변경 없음', () async {
      when(() => mockFestivalInteractionService.toggleLike(5)).thenThrow(Exception('err'));

      stubMember();
      final notifier = make(5);
      await notifier.toggleLike();

      expect(notifier.liked, false);
      expect(errors, ['like_failed']);
    });

    test('내 좋아요 여부를 알아내지 못하면 요청하지 않고 실패를 알린다', () async {
      when(() => mockFestivalInteractionService.isLiked(5))
          .thenThrow(Exception('err'));

      final notifier = make(5);
      await notifier.toggleLike();

      expect(notifier.liked, false);
      expect(errors, ['like_failed']);
      verifyNever(() => mockFestivalInteractionService.toggleLike(any()));
    });

    test('토글하는 동안 출발한 조회의 옛 응답이 결과를 덮어쓰지 않는다', () async {
      stubMember();
      final notifier = make(5);
      await notifier.loadLikeState();

      final toggled = Completer<void>();
      final stale = Completer<bool>();
      when(() => mockFestivalInteractionService.toggleLike(5))
          .thenAnswer((_) => toggled.future);
      when(() => mockFestivalInteractionService.isLiked(5))
          .thenAnswer((_) => stale.future);

      final toggling = notifier.toggleLike();
      await pumpEventQueue();
      final loading = notifier.loadLikeState();
      toggled.complete();
      await toggling;
      stale.complete(false);
      await loading;

      expect(notifier.liked, true);
    });
  });

  group('toggleDesc', () {
    test('descExpanded true → false로 전환', () {
      final notifier = make(5);
      expect(notifier.descExpanded, true);

      notifier.toggleDesc();

      expect(notifier.descExpanded, false);
    });

    test('descExpanded false → true로 전환', () {
      final notifier = make(5);
      notifier.descExpanded = false;

      notifier.toggleDesc();

      expect(notifier.descExpanded, true);
    });
  });
}
