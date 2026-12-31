import 'dart:async';

import 'package:feple/model/post_model.dart';
import 'package:feple/screen/main/tab/community_board/board_search_controller.dart';
import 'package:feple/service/post_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPostService extends Mock implements PostService {}

Post _post(int id) =>
    Post(id: id, title: '글$id', content: '내용', likeCount: 0, nickname: '작성자');

void main() {
  late _MockPostService service;
  late BoardSearchController controller;

  setUp(() {
    service = _MockPostService();
    controller = BoardSearchController(postService: service, boardType: 'FREE');
  });

  tearDown(() => controller.dispose());

  test('실패하면 이전 결과 대신 오류를 남기고, 재시도하면 복구된다', () async {
    when(() => service.searchInBoard('a', 'FREE')).thenAnswer((_) async => [_post(1)]);
    when(() => service.searchInBoard('b', 'FREE'))
        .thenAnswer((_) async => throw Exception('실패'));
    await controller.search('a');
    await controller.search('b');

    expect(controller.error, isNotNull);
    expect(controller.results, isNull);
    expect(controller.isSearching, isFalse);

    when(() => service.searchInBoard('b', 'FREE')).thenAnswer((_) async => [_post(2)]);
    await controller.retry();

    expect(controller.error, isNull);
    expect(controller.results!.single.id, 2);
  });

  test('입력 직후 재시도하면 실패한 검색어가 아니라 새 검색어로 찾는다', () async {
    when(() => service.searchInBoard('ab', 'FREE'))
        .thenAnswer((_) async => throw Exception('실패'));
    when(() => service.searchInBoard('abc', 'FREE')).thenAnswer((_) async => [_post(3)]);
    await controller.search('ab');

    controller.schedule('abc');
    await controller.retry();

    expect(controller.results!.single.id, 3);
  });

  test('clear 뒤에 도착한 응답은 결과를 되살리지 않는다', () async {
    final response = Completer<List<Post>>();
    when(() => service.searchInBoard('a', 'FREE')).thenAnswer((_) => response.future);

    final search = controller.search('a');
    controller.clear();
    response.complete([_post(1)]);
    await search;

    expect(controller.isActive, isFalse);
  });

  test('refresh는 결과를 최신화하고, 실패하면 기존 결과를 유지한다', () async {
    when(() => service.searchInBoard('a', 'FREE')).thenAnswer((_) async => [_post(1), _post(2)]);
    await controller.search('a');

    when(() => service.searchInBoard('a', 'FREE')).thenAnswer((_) async => [_post(2)]);
    await controller.refresh();
    expect(controller.results!.map((p) => p.id), [2]);

    when(() => service.searchInBoard('a', 'FREE'))
        .thenAnswer((_) async => throw Exception('실패'));
    expect(await controller.refresh(), isFalse);
    expect(controller.results!.map((p) => p.id), [2]);
    expect(controller.error, isNull);
  });
}
