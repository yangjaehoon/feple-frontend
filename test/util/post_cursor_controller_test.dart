import 'dart:async';

import 'package:dio/dio.dart';
import 'package:feple/common/post_cursor_controller.dart';
import 'package:feple/model/post_model.dart';
import 'package:flutter_test/flutter_test.dart';

Post _post(int id) => Post(id: id, title: '글$id', content: '내용', likeCount: 0, nickname: '작성자');

void main() {
  setUpAll(() => TestWidgetsFlutterBinding.ensureInitialized());

  group('PostCursorController.load', () {
    test('성공하면 posts와 hasMore/nextCursor를 채운다', () async {
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async => PostCursorPage(
          content: [_post(1), _post(2)],
          nextCursor: 2,
          hasNext: true,
        ),
      );

      await controller.load();

      expect(controller.posts.map((p) => p.id), [1, 2]);
      expect(controller.hasMore, isTrue);
      expect(controller.isLoading, isFalse);
      expect(controller.hasError, isFalse);
    });

    test('실패하면 hasError를 true로 설정한다', () async {
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async => throw Exception('실패'),
      );

      await controller.load();

      expect(controller.hasError, isTrue);
      expect(controller.isLoading, isFalse);
      expect(controller.posts, isEmpty);
    });

    test('나중에 시작한 load만 최종 상태에 반영된다 (오래된 응답 무시)', () async {
      final firstCompleter = Completer<PostCursorPage>();
      var callCount = 0;
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) {
          callCount++;
          if (callCount == 1) return firstCompleter.future;
          return Future.value(
            PostCursorPage(content: [_post(99)], nextCursor: null, hasNext: false),
          );
        },
      );

      final firstLoad = controller.load();
      await controller.load();
      firstCompleter.complete(
        PostCursorPage(content: [_post(1)], nextCursor: null, hasNext: false),
      );
      await firstLoad;

      expect(controller.posts.map((p) => p.id), [99]);
    });
  });

  group('PostCursorController.refresh', () {
    test('성공하면 posts를 새로 채운다', () async {
      var callCount = 0;
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async {
          callCount++;
          return PostCursorPage(content: [_post(callCount)], nextCursor: null, hasNext: false);
        },
      );

      await controller.load();
      await controller.refresh();

      expect(controller.posts.map((p) => p.id), [2]);
    });

    test('실패해도 예외를 던지지 않는다', () async {
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async => throw Exception('실패'),
      );

      await expectLater(controller.refresh(), completes);
    });

    test('실패하면 refreshError를 설정해 UI가 알림을 표시할 수 있게 한다', () async {
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async => throw Exception('실패'),
      );

      await controller.refresh();

      expect(controller.refreshError, isNotNull);
    });

    test('clearRefreshError 호출 후 refreshError는 null', () async {
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async => throw Exception('실패'),
      );

      await controller.refresh();
      expect(controller.refreshError, isNotNull);
      controller.clearRefreshError();

      expect(controller.refreshError, isNull);
    });
  });

  group('PostCursorController.loadMore', () {
    test('기존 posts 뒤에 새 페이지를 이어붙인다', () async {
      var callCount = 0;
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async {
          callCount++;
          if (callCount == 1) {
            return PostCursorPage(content: [_post(1)], nextCursor: 1, hasNext: true);
          }
          return PostCursorPage(content: [_post(2)], nextCursor: null, hasNext: false);
        },
      );

      await controller.load();
      await controller.loadMore();

      expect(controller.posts.map((p) => p.id), [1, 2]);
      expect(controller.hasMore, isFalse);
    });

    test('hasMore가 false면 추가 호출을 하지 않는다', () async {
      var callCount = 0;
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async {
          callCount++;
          return const PostCursorPage(content: [], nextCursor: null, hasNext: false);
        },
      );

      await controller.load();
      await controller.loadMore();

      expect(callCount, 1);
    });
  });

  group('PostCursorController 첫 로딩 중 refresh', () {
    test('refresh가 성공하면 로딩이 끝난다', () async {
      final first = Completer<PostCursorPage>();
      var calls = 0;
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async => ++calls == 1
            ? first.future
            : PostCursorPage(content: [_post(1)], hasNext: false),
      );

      final load = controller.load();
      await controller.refresh();
      first.complete(const PostCursorPage(content: [], hasNext: false));
      await load;

      expect(controller.isLoading, isFalse);
      expect(controller.posts.map((p) => p.id), [1]);
    });

    test('refresh가 조용히 실패해도 로딩에 갇히지 않고 에러를 보여준다', () async {
      final first = Completer<PostCursorPage>();
      var calls = 0;
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async =>
            ++calls == 1 ? first.future : throw Exception('실패'),
      );

      final load = controller.load();
      await controller.refresh(silent: true);
      first.complete(const PostCursorPage(content: [], hasNext: false));
      await load;

      expect(controller.isLoading, isFalse);
      expect(controller.hasError, isTrue);
    });
  });

  group('PostCursorController 글 하나 반영', () {
    Future<PostCursorController> loadedTwoPages() async {
      final controller = PostCursorController(
        pageSize: 2,
        fetchPage: ({cursor, size = 20}) async => cursor == null
            ? PostCursorPage(content: [_post(4), _post(3)], nextCursor: 3, hasNext: true)
            : PostCursorPage(content: [_post(2), _post(1)], hasNext: false),
      );
      await controller.load();
      await controller.loadMore();
      return controller;
    }

    test('syncPost는 쌓인 페이지를 유지하고 그 글만 바꾼다', () async {
      final controller = await loadedTwoPages();

      await controller.syncPost(
        2,
        () async => Post(id: 2, title: '수정됨', content: '내용', likeCount: 7, nickname: '작성자'),
      );

      expect(controller.posts.map((p) => p.id), [4, 3, 2, 1]);
      expect(controller.posts[2].title, '수정됨');
      expect(controller.posts[2].likeCount, 7);
    });

    test('syncPost는 목록에서 받은 인증 배지를 유지한다', () async {
      final certified = Post(
        id: 1, title: '글', content: '내용', likeCount: 0, nickname: '작성자', certified: true);
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async =>
            PostCursorPage(content: [certified], hasNext: false),
      );
      await controller.load();

      await controller.syncPost(1, () async => _post(1));

      expect(controller.posts.single.certified, isTrue);
    });

    test('syncPost가 404면 목록에서 빼고, 다른 실패면 그대로 둔다', () async {
      final controller = await loadedTwoPages();
      final request = RequestOptions(path: '/posts/2');

      await controller.syncPost(2, () async => throw Exception('오프라인'));
      expect(controller.posts, hasLength(4));

      await controller.syncPost(
        2,
        () async => throw DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 404),
        ),
      );
      expect(controller.posts.map((p) => p.id), [4, 3, 1]);
    });

    test('다시 받는 동안에는 옛 커서로 다음 페이지를 받지 않는다', () async {
      final slow = Completer<PostCursorPage>();
      final cursors = <int?>[];
      var isReloading = false;
      final controller = PostCursorController(
        fetchPage: ({cursor, size = 20}) async {
          cursors.add(cursor);
          if (isReloading) return slow.future;
          return PostCursorPage(content: [_post(9)], nextCursor: 9, hasNext: true);
        },
      );
      await controller.load();

      isReloading = true;
      final reloading = controller.reload();
      await controller.loadMore();
      slow.complete(
        PostCursorPage(content: [_post(8)], nextCursor: 8, hasNext: true),
      );
      await reloading;
      expect(cursors, [null, null]);

      isReloading = false;
      await controller.loadMore();
      expect(cursors, [null, null, 8]);
    });

    test('reload는 보고 있던 분량만큼 이어 받는다', () async {
      final controller = await loadedTwoPages();

      await controller.reload();

      expect(controller.posts.map((p) => p.id), [4, 3, 2, 1]);
      expect(controller.hasMore, isFalse);
    });

    test('removePost는 글을 바로 빼고, 밀린 페이지를 서버 기준으로 다시 맞춘다', () async {
      // 인기순처럼 커서가 페이지 번호인 목록 — 삭제로 뒤 글이 한 칸씩 당겨진다
      final server = [5, 4, 3, 2, 1];
      final controller = PostCursorController(
        pageSize: 2,
        fetchPage: ({cursor, size = 20}) async {
          final page = cursor ?? 0;
          final ids = server.skip(page * 2).take(2);
          return PostCursorPage(
            content: ids.map(_post).toList(),
            nextCursor: page + 1,
            hasNext: server.length > (page + 1) * 2,
          );
        },
      );
      await controller.load();

      server.remove(5);
      controller.removePost(5);
      expect(controller.posts.map((p) => p.id), [4]);
      await pumpEventQueue();
      await controller.loadMore();

      expect(controller.posts.map((p) => p.id), [4, 3, 2, 1]);
    });

    test('다음 페이지를 받는 중에 삭제하면 옛 응답으로 되살아나지 않는다', () async {
      final slow = Completer<PostCursorPage>();
      final server = [3, 2, 1];
      final controller = PostCursorController(
        pageSize: 2,
        fetchPage: ({cursor, size = 20}) async => cursor == null
            ? PostCursorPage(
                content: server.take(2).map(_post).toList(),
                nextCursor: 2,
                hasNext: server.length > 2,
              )
            : slow.future,
      );
      await controller.load();
      final loadingMore = controller.loadMore();

      server.remove(1);
      controller.removePost(1);
      slow.complete(PostCursorPage(content: [_post(1)], hasNext: false));
      await loadingMore;
      await pumpEventQueue();

      expect(controller.posts.map((p) => p.id), [3, 2]);
    });
  });
}
