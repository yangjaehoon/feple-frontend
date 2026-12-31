import 'dart:async';
import 'package:feple/model/post_model.dart';

import 'package:feple/common/app_events.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/comment_detail.dart';
import 'package:feple/screen/main/tab/community_board/post_detail_notifier.dart';
import 'package:feple/service/comment_service.dart';
import 'package:feple/service/post_service.dart';
import 'package:feple/service/scrap_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockPostService extends Mock implements PostService {}
class MockCommentService extends Mock implements CommentService {}
class MockScrapService extends Mock implements ScrapService {}

CommentDetail _comment({int id = 1, int likeCount = 0, bool liked = false, int? parentId}) =>
    CommentDetail(
      id: id,
      postId: 1,
      userId: 10,
      nickname: 'user',
      content: '댓글',
      createdAt: DateTime(2025),
      certified: false,
      likeCount: likeCount,
      liked: liked,
      parentId: parentId,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockPostService mockPostService;
  late MockCommentService mockCommentService;
  late MockScrapService mockScrapService;
  late PostDetailNotifier notifier;

  setUp(() {
    mockPostService = MockPostService();
    mockCommentService = MockCommentService();
    mockScrapService = MockScrapService();

    if (sl.isRegistered<PostService>()) sl.unregister<PostService>();
    if (sl.isRegistered<CommentService>()) sl.unregister<CommentService>();
    if (sl.isRegistered<ScrapService>()) sl.unregister<ScrapService>();

    sl.registerSingleton<PostService>(mockPostService);
    sl.registerSingleton<CommentService>(mockCommentService);
    sl.registerSingleton<ScrapService>(mockScrapService);

    notifier = PostDetailNotifier(postId: 1, initialLikeCount: 10, initialViewCount: 0);
  });

  tearDown(() {
    sl.unregister<PostService>();
    sl.unregister<CommentService>();
    sl.unregister<ScrapService>();
  });

  group('refresh', () {
    test('조회수는 증가시키지 않고 댓글·상태만 다시 불러온다', () async {
      when(() => mockPostService.fetchCounts(1))
          .thenAnswer((_) async => (likeCount: 5, scrapCount: 2));
      when(() => mockPostService.isLiked(1)).thenAnswer((_) async => true);
      when(() => mockScrapService.isScraped(1)).thenAnswer((_) async => false);
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => [_comment(id: 1)]);

      await notifier.refresh();

      expect(notifier.comments.length, 1);
      expect(notifier.likeCount, 5);
      verifyNever(() => mockPostService.incrementPostView(1));
    });

    test('일부 fetch 실패 시 크래시 없이 onError로 실패를 알린다', () async {
      String? errorKey;
      notifier = PostDetailNotifier(
        postId: 1,
        initialLikeCount: 10,
        initialViewCount: 0,
        onError: (key) => errorKey = key,
      );
      when(() => mockPostService.fetchCounts(1)).thenThrow(Exception('network'));
      when(() => mockPostService.isLiked(1)).thenThrow(Exception('network'));
      when(() => mockScrapService.isScraped(1)).thenThrow(Exception('network'));
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => [_comment(id: 1)]);

      await expectLater(notifier.refresh(), completes);

      expect(errorKey, isNotNull);
    });
  });

  group('fetchComments', () {
    test('성공 시 comments 목록 채움', () async {
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => [_comment(id: 1), _comment(id: 2)]);

      await notifier.fetchComments();

      expect(notifier.comments.length, 2);
    });

    test('서비스 예외 시 크래시 없이 comments 빈 상태 유지', () async {
      when(() => mockCommentService.fetchPostComments(1))
          .thenThrow(Exception('network'));

      await expectLater(notifier.fetchComments(), completes);

      expect(notifier.comments, isEmpty);
    });
  });

  group('submitComment', () {
    test('빈 댓글이면 commentError 설정, 서비스 미호출', () async {
      await notifier.submitComment('');

      expect(notifier.commentError, 'enter_comment_please');
      verifyNever(() => mockCommentService.submitComment(
          content: any(named: 'content'),
          postId: any(named: 'postId'),
          parentId: any(named: 'parentId')));
    });

    test('성공 시 comments 갱신, onSuccess 호출, isSubmitting false', () async {
      when(() => mockCommentService.submitComment(
            content: '내용',
            postId: 1,
            parentId: null,
          )).thenAnswer((_) async {});
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => [_comment()]);

      String? posted;
      final n = PostDetailNotifier(
        postId: 1, initialLikeCount: 10, initialViewCount: 0,
        onSuccess: (key) => posted = key,
      );
      await n.submitComment('내용');

      expect(posted, 'comment_posted');
      expect(n.comments.length, 1);
      expect(n.isSubmitting, false);
      n.dispose();
    });

    test('대댓글(parentId 지정) 성공 시 parentId 전달', () async {
      when(() => mockCommentService.submitComment(
            content: '대댓글',
            postId: 1,
            parentId: 42,
          )).thenAnswer((_) async {});
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => []);

      await notifier.submitComment('대댓글', parentId: 42);

      verify(() => mockCommentService.submitComment(
          content: '대댓글', postId: 1, parentId: 42)).called(1);
    });

    test('서비스 예외 시 onError 호출, isSubmitting false 복구', () async {
      when(() => mockCommentService.submitComment(
            content: '내용',
            postId: 1,
            parentId: null,
          )).thenThrow(Exception('err'));

      String? errorKey;
      final n = PostDetailNotifier(
        postId: 1, initialLikeCount: 10, initialViewCount: 0,
        onError: (key) => errorKey = key,
      );
      await n.submitComment('내용');

      expect(errorKey, 'comment_failed');
      expect(n.isSubmitting, false);
      n.dispose();
    });

    test('제출 중 다시 호출하면 무시 — 중복 제출 방지', () async {
      final completer = Completer<void>();
      when(() => mockCommentService.submitComment(
            content: '내용',
            postId: 1,
            parentId: null,
          )).thenAnswer((_) => completer.future);

      final first = notifier.submitComment('내용');
      final second = notifier.submitComment('내용');
      completer.complete();
      await Future.wait([first, second]);

      verify(() => mockCommentService.submitComment(
          content: '내용', postId: 1, parentId: null)).called(1);
    });

    test('성공 시 postChanged 이벤트로 postId 전달 — 게시판 목록의 댓글 수 갱신 트리거', () async {
      when(() => mockCommentService.submitComment(
            content: '내용',
            postId: 1,
            parentId: null,
          )).thenAnswer((_) async {});
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => []);

      await notifier.submitComment('내용');

      expect(AppEvents.postChanged.value?.postId, 1);
    });
  });

  group('toggleLike', () {
    test('userId null이면 서비스 미호출, 상태 변경 없음', () async {
      await notifier.toggleLike(null);

      verifyNever(() => mockPostService.toggleLike(any()));
      expect(notifier.liked, false);
    });

    test('isToggling 중 재호출 무시', () async {
      when(() => mockPostService.toggleLike(1)).thenAnswer((_) async {});

      final f1 = notifier.toggleLike(1);
      final f2 = notifier.toggleLike(1);
      await Future.wait([f1, f2]);

      verify(() => mockPostService.toggleLike(1)).called(1);
    });

    test('liked=false → true 낙관적 업데이트, likeCount+1', () async {
      when(() => mockPostService.toggleLike(1)).thenAnswer((_) async {});
      notifier.liked = false;
      notifier.likeCount = 10;

      await notifier.toggleLike(1);

      expect(notifier.liked, true);
      expect(notifier.likeCount, 11);
      expect(notifier.isToggling, false);
    });

    test('서비스 예외 시 liked·likeCount 롤백', () async {
      when(() => mockPostService.toggleLike(1)).thenThrow(Exception('err'));

      String? errorKey;
      final n = PostDetailNotifier(
        postId: 1, initialLikeCount: 10, initialViewCount: 0,
        onError: (key) => errorKey = key,
      );
      n.liked = false;

      await n.toggleLike(1);

      expect(n.liked, false);
      expect(n.likeCount, 10);
      expect(n.isToggling, false);
      expect(errorKey, 'like_failed');
      n.dispose();
    });
  });

  group('toggleScrap', () {
    test('userId null이면 서비스 미호출', () async {
      await notifier.toggleScrap(null);

      verifyNever(() => mockScrapService.toggleScrap(any()));
    });

    test('isScrapping 중 재호출 무시', () async {
      when(() => mockScrapService.toggleScrap(1)).thenAnswer((_) async {});

      final f1 = notifier.toggleScrap(1);
      final f2 = notifier.toggleScrap(1);
      await Future.wait([f1, f2]);

      verify(() => mockScrapService.toggleScrap(1)).called(1);
    });

    test('scraped=false → true 낙관적 업데이트, scrapCount+1', () async {
      when(() => mockScrapService.toggleScrap(1)).thenAnswer((_) async {});
      notifier.scraped = false;
      notifier.scrapCount = 5;

      await notifier.toggleScrap(1);

      expect(notifier.scraped, true);
      expect(notifier.scrapCount, 6);
      expect(notifier.isScrapping, false);
    });

    test('서비스 예외 시 scraped·scrapCount 롤백', () async {
      when(() => mockScrapService.toggleScrap(1)).thenThrow(Exception('err'));

      String? errorKey;
      final n = PostDetailNotifier(
        postId: 1, initialLikeCount: 10, initialViewCount: 0,
        onError: (key) => errorKey = key,
      );
      n.scraped = false;
      n.scrapCount = 5;

      await n.toggleScrap(1);

      expect(n.scraped, false);
      expect(n.scrapCount, 5);
      expect(n.isScrapping, false);
      expect(errorKey, 'scrap_failed');
      n.dispose();
    });
  });

  group('toggleCommentLike', () {
    test('userId null이면 서비스 미호출', () async {
      await notifier.toggleCommentLike(1, null);

      verifyNever(() => mockCommentService.toggleCommentLike(any()));
    });

    test('commentId가 comments에 없으면 상태 변경 없음', () async {
      when(() => mockCommentService.toggleCommentLike(99))
          .thenAnswer((_) async => (liked: true, likeCount: 1));
      notifier.comments = [_comment(id: 1, liked: false)];

      await notifier.toggleCommentLike(99, 10);

      expect(notifier.comments.first.liked, false);
    });

    test('성공 시 해당 댓글 liked·likeCount 갱신', () async {
      when(() => mockCommentService.toggleCommentLike(1))
          .thenAnswer((_) async => (liked: true, likeCount: 5));
      notifier.comments = [_comment(id: 1, likeCount: 4, liked: false)];

      await notifier.toggleCommentLike(1, 10);

      expect(notifier.comments.first.liked, true);
      expect(notifier.comments.first.likeCount, 5);
    });

    test('서비스 예외 시 크래시 없이 상태 유지', () async {
      when(() => mockCommentService.toggleCommentLike(1))
          .thenThrow(Exception('err'));
      notifier.comments = [_comment(id: 1, liked: false)];

      await expectLater(notifier.toggleCommentLike(1, 10), completes);

      expect(notifier.comments.first.liked, false);
    });
  });

  group('게스트로 연 뒤 로그인', () {
    late PostDetailNotifier guest;
    final errors = <String>[];

    setUp(() {
      errors.clear();
      guest = PostDetailNotifier(
        postId: 1,
        initialLikeCount: 10,
        initialViewCount: 0,
        isGuest: true,
        onError: errors.add,
      );
      when(() => mockPostService.fetchCounts(1))
          .thenAnswer((_) async => (likeCount: 10, scrapCount: 3));
      when(() => mockPostService.isLiked(1)).thenAnswer((_) async => false);
      when(() => mockScrapService.isScraped(1)).thenAnswer((_) async => false);
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => [_comment(id: 5)]);
      when(() => mockPostService.toggleLike(1)).thenAnswer((_) async {});
      when(() => mockScrapService.toggleScrap(1)).thenAnswer((_) async {});
      when(() => mockCommentService.toggleCommentLike(5))
          .thenAnswer((_) async {});
    });

    tearDown(() => guest.dispose());

    test('이미 좋아요한 글이면 취소하지 않고 켜진 상태로 보여준다', () async {
      when(() => mockPostService.isLiked(1)).thenAnswer((_) async => true);

      await guest.toggleLike(10);

      expect(guest.liked, true);
      expect(guest.likeCount, 10);
      verifyNever(() => mockPostService.toggleLike(1));
    });

    test('이미 스크랩한 글이면 취소하지 않는다', () async {
      when(() => mockScrapService.isScraped(1)).thenAnswer((_) async => true);

      await guest.toggleScrap(10);

      expect(guest.scraped, true);
      verifyNever(() => mockScrapService.toggleScrap(1));
    });

    test('좋아요하지 않은 글이면 좋아요하고, 다음 토글은 바로 취소한다', () async {
      await guest.toggleLike(10);
      expect(guest.liked, true);
      expect(guest.likeCount, 11);

      await guest.toggleLike(10);
      expect(guest.liked, false);
      verify(() => mockPostService.toggleLike(1)).called(2);
      verify(() => mockPostService.isLiked(1)).called(1);
    });

    test('내 좋아요 여부를 못 불러오면 토글하지 않고 실패를 알린다', () async {
      when(() => mockPostService.isLiked(1))
          .thenAnswer((_) async => throw Exception('offline'));

      await guest.toggleLike(10);

      expect(errors, ['like_failed']);
      verifyNever(() => mockPostService.toggleLike(1));
    });

    test('게스트로 시작한 조회가 늦게 끝나도 동기화한 좋아요를 덮어쓰지 않는다', () async {
      final slowCounts = Completer<({int likeCount, int scrapCount})>();
      when(() => mockPostService.fetchCounts(1))
          .thenAnswer((_) => slowCounts.future);
      final guestLoad = guest.loadPostState();

      when(() => mockPostService.fetchCounts(1))
          .thenAnswer((_) async => (likeCount: 10, scrapCount: 3));
      when(() => mockPostService.isLiked(1)).thenAnswer((_) async => true);
      await guest.toggleLike(10);
      slowCounts.complete((likeCount: 9, scrapCount: 3));
      await guestLoad;

      expect(guest.liked, true);
      expect(guest.likeCount, 10);
    });

    test('먼저 출발한 댓글 조회가 늦게 끝나도 최신 결과를 덮어쓰지 않는다', () async {
      final slow = Completer<List<CommentDetail>>();
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) => slow.future);
      final older = guest.fetchComments();

      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => [_comment(id: 5, liked: true)]);
      await guest.fetchComments();
      slow.complete([_comment(id: 5)]);

      expect(await older, true);
      expect(guest.comments.single.liked, true);
    });

    test('댓글을 못 불러와도 글 좋아요는 된다', () async {
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => throw Exception('500'));

      await guest.toggleLike(10);

      expect(guest.liked, true);
      verify(() => mockPostService.toggleLike(1)).called(1);
    });

    test('좋아요 동기화 중에 스크랩을 눌러도 기존 스크랩을 취소하지 않는다', () async {
      final scraped = Completer<bool>();
      when(() => mockScrapService.isScraped(1)).thenAnswer((_) => scraped.future);

      final like = guest.toggleLike(10);
      final scrap = guest.toggleScrap(10);
      scraped.complete(true);
      await Future.wait([like, scrap]);

      expect(guest.liked, true);
      expect(guest.scraped, true);
      verifyNever(() => mockScrapService.toggleScrap(1));
      verify(() => mockScrapService.isScraped(1)).called(1);
    });

    test('이미 채워진 댓글 하트를 누르면 좋아요를 취소한다', () async {
      // 로그인 후 댓글 등록 등으로 회원 기준 댓글을 이미 받은 상태
      final mine = _comment(id: 5, liked: true, likeCount: 1);
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => [mine]);
      guest.comments = [mine];

      expect(await guest.toggleCommentLike(5, 10), true);

      expect(guest.comments.single.liked, false);
      verify(() => mockCommentService.toggleCommentLike(5)).called(1);
    });

    test('댓글 동기화 중에 화면을 떠나면 옛 상태로 토글하지 않는다', () async {
      final fetched = Completer<List<CommentDetail>>();
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) => fetched.future);
      final leaving = PostDetailNotifier(
        postId: 1,
        initialLikeCount: 0,
        initialViewCount: 0,
        isGuest: true,
      )..comments = [_comment(id: 5)];

      final toggle = leaving.toggleCommentLike(5, 10);
      leaving.dispose();
      fetched.complete([_comment(id: 5, liked: true)]);

      expect(await toggle, false);
      verifyNever(() => mockCommentService.toggleCommentLike(5));
    });

    test('이미 좋아요한 댓글이면 취소하지 않는다', () async {
      when(() => mockCommentService.fetchPostComments(1))
          .thenAnswer((_) async => [_comment(id: 5, liked: true, likeCount: 1)]);
      guest.comments = [_comment(id: 5, likeCount: 1)];

      expect(await guest.toggleCommentLike(5, 10), true);

      expect(guest.comments.single.liked, true);
      verifyNever(() => mockCommentService.toggleCommentLike(5));
    });
  });

  group('deleteComment', () {
    final comments = [
      _comment(id: 1),
      _comment(id: 2, parentId: 1),
      _comment(id: 3),
    ];

    test('답글이 달린 댓글을 지워도 답글은 남는다', () async {
      when(() => mockCommentService.deleteComment(1)).thenAnswer((_) async {});
      notifier.comments = comments;

      await notifier.deleteComment(1);

      expect(notifier.comments.map((c) => c.id), [2, 3]);
    });

    test('실패하면 원래 자리에 되돌린다', () async {
      when(() => mockCommentService.deleteComment(1))
          .thenAnswer((_) async => throw Exception('err'));
      notifier.comments = comments;

      await notifier.deleteComment(1);

      expect(notifier.comments.map((c) => c.id), [1, 2, 3]);
    });
  });

  group('updatePost', () {
    const draft = PostDraft(title: '새 제목', content: '새 내용');

    setUp(() {
      AppEvents.postChanged.value = null;
      when(() => mockPostService.updatePost(
            postId: 1,
            title: any(named: 'title'),
            content: any(named: 'content'),
            imageObjectKeys: any(named: 'imageObjectKeys'),
          )).thenAnswer((_) async {});
    });

    test('수정 후 서버가 저장한 이미지 주소를 돌려주고 목록에 알린다', () async {
      when(() => mockPostService.fetchPost(1)).thenAnswer((_) async => Post(
            id: 1,
            title: '새 제목',
            content: '새 내용',
            likeCount: 0,
            nickname: '작성자',
            imageUrls: const ['https://cdn/a.jpg'],
          ));

      expect(await notifier.updatePost(draft), ['https://cdn/a.jpg']);
      expect(AppEvents.postChanged.value?.postId, 1);
    });

    test('수정은 됐지만 다시 조회하지 못하면 null을 돌려준다', () async {
      when(() => mockPostService.fetchPost(1))
          .thenAnswer((_) async => throw Exception('offline'));

      expect(await notifier.updatePost(draft), isNull);
      expect(AppEvents.postChanged.value?.postId, 1);
    });

    test('수정이 실패하면 예외를 그대로 올리고 목록에 알리지 않는다', () async {
      when(() => mockPostService.updatePost(
            postId: 1,
            title: any(named: 'title'),
            content: any(named: 'content'),
            imageObjectKeys: any(named: 'imageObjectKeys'),
          )).thenAnswer((_) async => throw Exception('500'));

      await expectLater(notifier.updatePost(draft), throwsException);
      expect(AppEvents.postChanged.value, isNull);
    });
  });
}
