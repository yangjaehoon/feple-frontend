import 'dart:async';

import 'package:feple/injection.dart';
import 'package:feple/model/notification_model.dart';
import 'package:feple/model/notification_page.dart';
import 'package:feple/model/notification_type.dart';
import 'package:feple/screen/notification/notification_notifier.dart';
import 'package:feple/service/notification_feedable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockNotificationFeedable extends Mock implements NotificationFeedable {}

NotificationModel _item(int id, {bool read = false, NotificationType? type}) =>
    NotificationModel(
      id: id,
      type: type ?? NotificationType.newComment,
      title: 'title $id',
      body: 'body $id',
      read: read,
    );

NotificationPage _page(List<NotificationModel> items, {bool hasMore = false}) =>
    NotificationPage(items: items, hasMore: hasMore);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockNotificationFeedable mockService;
  late NotificationNotifier notifier;

  setUpAll(() {
    registerFallbackValue(NotificationFilter.all);
  });

  setUp(() {
    mockService = MockNotificationFeedable();
    if (sl.isRegistered<NotificationFeedable>()) {
      sl.unregister<NotificationFeedable>();
    }
    sl.registerSingleton<NotificationFeedable>(mockService);
    NotificationNotifier.resetPendingDeletesForTest();
    notifier = NotificationNotifier();
  });

  tearDown(() {
    notifier.dispose();
    sl.unregister<NotificationFeedable>();
  });

  group('load', () {
    test('성공 시 items 채움, isLoading=false, hasError=false', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1), _item(2)]));

      await notifier.load();

      expect(notifier.items.length, 2);
      expect(notifier.isLoading, false);
      expect(notifier.hasError, false);
    });

    test('실패 시 hasError=true, isLoading=false', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenThrow(Exception('network'));

      await notifier.load();

      expect(notifier.hasError, true);
      expect(notifier.isLoading, false);
      expect(notifier.items, isEmpty);
    });

    test('load 재호출 시 이전 items 초기화 후 새 데이터 반영', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1)]));
      await notifier.load();

      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(2), _item(3)]));
      await notifier.load();

      expect(notifier.items.map((n) => n.id).toList(), [2, 3]);
    });

    test('hasMore=true이면 loadMore 가능', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1)], hasMore: true));

      await notifier.load();

      when(() => mockService.fetchPage(1, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(2)], hasMore: false));
      await notifier.loadMore();

      expect(notifier.items.length, 2);
    });
  });

  group('refresh', () {
    test('items가 비어 있으면 force=false여도 fetch', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1)]));

      await notifier.refresh();

      expect(notifier.items.length, 1);
    });

    test('3분 이내 로드된 items가 있으면 force=false 시 스킵', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1)]));
      await notifier.load();

      // 추가 fetch 없이 통과해야 함
      await notifier.refresh(force: false);

      verify(() => mockService.fetchPage(0, filter: any(named: 'filter'))).called(1);
    });

    test('force=true이면 stale 여부 무관하게 fetch', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1)]));
      await notifier.load();

      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(2)]));
      await notifier.refresh(force: true);

      expect(notifier.items.first.id, 2);
    });
  });

  group('loadMore', () {
    setUp(() async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1)], hasMore: true));
      await notifier.load();
    });

    test('페이지를 누적해서 추가', () async {
      when(() => mockService.fetchPage(1, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(2)], hasMore: false));

      await notifier.loadMore();

      expect(notifier.items.map((n) => n.id).toList(), [1, 2]);
    });

    test('isLoadingMore 중 재호출 무시', () async {
      when(() => mockService.fetchPage(1, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(2)]));

      final f1 = notifier.loadMore();
      final f2 = notifier.loadMore();
      await Future.wait([f1, f2]);

      verify(() => mockService.fetchPage(1, filter: any(named: 'filter'))).called(1);
    });

    test('hasMore=false이면 loadMore 호출 무시', () async {
      when(() => mockService.fetchPage(1, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([], hasMore: false));
      await notifier.loadMore();

      await notifier.loadMore();

      verify(() => mockService.fetchPage(1, filter: any(named: 'filter'))).called(1);
    });
  });

  group('setFilter', () {
    test('filter 변경 시 load 재호출', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([]));
      await notifier.load();

      notifier.setFilter(NotificationFilter.comment);
      await Future.delayed(Duration.zero); // load() 완료 대기

      verify(() => mockService.fetchPage(0, filter: any(named: 'filter'))).called(2);
      expect(notifier.filter, NotificationFilter.comment);
    });

    test('동일 filter 재설정 시 load 안 함', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([]));
      await notifier.load();

      notifier.setFilter(NotificationFilter.all);

      verify(() => mockService.fetchPage(0, filter: any(named: 'filter'))).called(1);
    });
  });

  group('markRead', () {
    setUp(() async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1, read: false)]));
      await notifier.load();
    });

    test('읽지 않은 알림 markRead 시 read=true로 낙관적 업데이트', () async {
      when(() => mockService.markRead(1)).thenAnswer((_) async {});

      await notifier.markRead(notifier.items.first);

      expect(notifier.items.first.read, true);
    });

    test('이미 read인 알림은 서비스 호출 안 함', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1, read: true)]));
      await notifier.load();

      await notifier.markRead(notifier.items.first);

      verifyNever(() => mockService.markRead(any()));
    });
  });

  group('markAllRead', () {
    test('미읽음 알림이 있으면 모두 read=true로 업데이트', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1), _item(2, read: true)]));
      await notifier.load();
      when(() => mockService.markAllRead()).thenAnswer((_) async {});

      await notifier.markAllRead();

      expect(notifier.items.every((n) => n.read), true);
    });

    test('모두 이미 read이면 서비스 호출 안 함', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async =>
              _page([_item(1, read: true), _item(2, read: true)]));
      await notifier.load();

      await notifier.markAllRead();

      verifyNever(() => mockService.markAllRead());
    });
  });

  group('hasUnread', () {
    test('미읽음 알림이 있으면 true', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1, read: false)]));
      await notifier.load();
      expect(notifier.hasUnread, true);
    });

    test('모두 읽음이면 false', () async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1, read: true)]));
      await notifier.load();
      expect(notifier.hasUnread, false);
    });
  });

  group('removeLocally / undoDismiss', () {
    late NotificationModel item1;

    setUp(() async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1), _item(2), _item(3)]));
      await notifier.load();
      item1 = notifier.items.first;
    });

    test('removeLocally 시 해당 알림이 목록에서 제거됨', () {
      notifier.removeLocally(item1);
      expect(notifier.items.any((n) => n.id == 1), false);
    });

    test('undoDismiss 시 원래 인덱스에 복원됨', () {
      notifier.removeLocally(item1);
      notifier.undoDismiss(item1);

      expect(notifier.items.first.id, 1);
    });

    test('이미 목록에 있는 알림은 undoDismiss 무시', () {
      notifier.undoDismiss(item1);
      // 중복 삽입 없어야 함
      expect(notifier.items.where((n) => n.id == 1).length, 1);
    });

    test('savedIndex가 목록 범위 초과 시 index=0에 삽입', () {
      // 3개 중 마지막 (index=2)를 remove 후 앞 2개도 제거하면 savedIndex가 범위 초과
      final item3 = notifier.items.last;
      notifier.removeLocally(item3); // savedIndex=2
      notifier.removeLocally(notifier.items.last); // index 1
      notifier.removeLocally(notifier.items.last); // index 0

      notifier.undoDismiss(item3); // savedIndex=2, 하지만 목록이 비어있으므로 index=0
      expect(notifier.items.first.id, 3);
    });
  });

  group('confirmDismiss', () {
    setUp(() async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1), _item(2)]));
      await notifier.load();
    });

    test('일반 알림은 서비스 delete 호출', () async {
      when(() => mockService.delete(1)).thenAnswer((_) async {});
      final item = notifier.items.first;
      notifier.removeLocally(item);

      await notifier.confirmDismiss(item);

      verify(() => mockService.delete(1)).called(1);
    });

    test('adminBroadcast 타입도 서비스 delete 호출 — UI에서 스와이프 자체를 막으므로 도달 시 동일하게 삭제', () async {
      final broadcastItem =
          _item(99, type: NotificationType.adminBroadcast);
      when(() => mockService.delete(99)).thenAnswer((_) async {});
      notifier.removeLocally(broadcastItem);

      await notifier.confirmDismiss(broadcastItem);

      verify(() => mockService.delete(99)).called(1);
    });

    test('서버 삭제 실패 시 항목을 목록에 복원하고 deleteError를 설정한다', () async {
      when(() => mockService.delete(1)).thenThrow(Exception('network'));
      final item = notifier.items.first;
      notifier.removeLocally(item);

      await notifier.confirmDismiss(item);

      expect(notifier.items.any((n) => n.id == 1), isTrue);
      expect(notifier.deleteError, isNotNull);
    });

    test('clearDeleteError 호출 후 deleteError는 null', () async {
      when(() => mockService.delete(1)).thenThrow(Exception('network'));
      final item = notifier.items.first;
      notifier.removeLocally(item);
      await notifier.confirmDismiss(item);
      expect(notifier.deleteError, isNotNull);

      notifier.clearDeleteError();

      expect(notifier.deleteError, isNull);
    });
  });

  group('전체 삭제 (removeAllLocally/undoDeleteAll/confirmDeleteAll)', () {
    setUp(() async {
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => _page([_item(1), _item(2)]));
      await notifier.load();
    });

    test('removeAllLocally 시 목록이 즉시 비워짐', () {
      notifier.removeAllLocally();
      expect(notifier.items, isEmpty);
    });

    test('confirmDeleteAll 시에만 서비스 deleteAll 호출', () async {
      when(() => mockService.deleteAll()).thenAnswer((_) async {});
      notifier.removeAllLocally();

      await notifier.confirmDeleteAll();

      verify(() => mockService.deleteAll()).called(1);
    });

    test('undoDeleteAll 시 원래 목록으로 복원되고 서비스는 호출 안 됨', () {
      notifier.removeAllLocally();

      notifier.undoDeleteAll();

      expect(notifier.items.map((n) => n.id), [1, 2]);
      verifyNever(() => mockService.deleteAll());
    });

    test('confirmDeleteAll 서버 실패 시 원래 목록으로 복원하고 deleteError를 설정한다', () async {
      when(() => mockService.deleteAll()).thenThrow(Exception('network'));
      notifier.removeAllLocally();

      await notifier.confirmDeleteAll();

      expect(notifier.items.map((n) => n.id), [1, 2]);
      expect(notifier.deleteError, isNotNull);
    });
  });

  group('필터 전환 중 늦게 도착한 응답', () {
    late Map<NotificationFilter, Completer<NotificationPage>> firstPages;

    setUp(() {
      firstPages = {
        for (final f in NotificationFilter.values) f: Completer<NotificationPage>(),
      };
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((i) => firstPages[
                  i.namedArguments[#filter] as NotificationFilter]!
              .future);
    });

    test('이전 필터의 첫 페이지가 새 목록을 덮어쓰지 않는다', () async {
      unawaited(notifier.load());
      notifier.setFilter(NotificationFilter.cert);

      firstPages[NotificationFilter.cert]!.complete(_page([_item(10)]));
      await pumpEventQueue();
      firstPages[NotificationFilter.all]!.complete(_page([_item(1), _item(2)]));
      await pumpEventQueue();

      expect(notifier.items.map((n) => n.id), [10]);
      expect(notifier.isLoading, false);
    });

    test('이전 필터의 첫 페이지가 먼저 와도 로딩 상태를 유지한다', () async {
      unawaited(notifier.load());
      notifier.setFilter(NotificationFilter.cert);

      firstPages[NotificationFilter.all]!.complete(_page([_item(1)]));
      await pumpEventQueue();

      expect(notifier.items, isEmpty);
      expect(notifier.isLoading, true);
    });

    test('이전 필터의 다음 페이지가 새 목록에 섞이지 않는다', () async {
      firstPages[NotificationFilter.all]!
          .complete(_page([_item(1)], hasMore: true));
      await notifier.load();
      final nextPage = Completer<NotificationPage>();
      when(() => mockService.fetchPage(1, filter: any(named: 'filter')))
          .thenAnswer((_) => nextPage.future);
      unawaited(notifier.loadMore());

      firstPages[NotificationFilter.cert]!.complete(_page([_item(10)]));
      notifier.setFilter(NotificationFilter.cert);
      await pumpEventQueue();
      nextPage.complete(_page([_item(2)]));
      await pumpEventQueue();

      expect(notifier.items.map((n) => n.id), [10]);
      expect(notifier.isLoadingMore, false);
    });
  });

  group('목록이 밀렸을 때 추가 로드', () {
    // 서버처럼 오프셋으로 잘라 주는 가짜 목록 — 최신(큰 id)이 앞에 온다
    late List<NotificationModel> server;

    setUp(() async {
      server = [for (var id = 50; id > 0; id--) _item(id)];
      when(() => mockService.fetchPage(any(), filter: any(named: 'filter')))
          .thenAnswer((i) async {
        final start = (i.positionalArguments.first as int) * 20;
        return _page(
          server.skip(start).take(20).toList(),
          hasMore: start + 20 < server.length,
        );
      });
      when(() => mockService.delete(any())).thenAnswer((i) async {
        server.removeWhere((n) => n.id == i.positionalArguments.first);
      });
      await notifier.load();
    });

    Future<void> loadAll() async {
      for (var i = 0; i < 5; i++) {
        await notifier.loadMore();
      }
    }

    test('알림을 지운 뒤에도 다음 알림을 건너뛰지 않는다', () async {
      for (final item in notifier.items.take(3).toList()) {
        notifier.removeLocally(item);
        await notifier.confirmDismiss(item);
      }

      await loadAll();

      expect(notifier.items.map((n) => n.id), [for (var id = 47; id > 0; id--) id]);
    });

    test('삭제 요청이 진행 중이면 끝난 뒤의 목록으로 이어받는다', () async {
      final deleteDone = Completer<void>();
      when(() => mockService.delete(any())).thenAnswer((i) {
        server.removeWhere((n) => n.id == i.positionalArguments.first);
        return deleteDone.future;
      });
      final item = notifier.items.first;
      notifier.removeLocally(item);
      unawaited(notifier.confirmDismiss(item));
      final loading = notifier.loadMore();
      await pumpEventQueue();
      deleteDone.complete();
      await loading;

      await loadAll();

      expect(notifier.items.map((n) => n.id), [for (var id = 49; id > 0; id--) id]);
    });

    test('새로고침 뒤 삭제를 취소해도 나머지 알림이 빠지지 않는다', () async {
      await notifier.loadMore();
      final item = notifier.items[35];
      notifier.removeLocally(item);
      await notifier.refresh(force: true);
      notifier.undoDismiss(item);

      await loadAll();

      expect(notifier.items.map((n) => n.id).toSet(),
          {for (var id = 50; id > 0; id--) id});
      expect(notifier.items.length, 50);
    });

    test('추가 로드를 중단시킨 새로고침이 실패해도 로딩 표시가 남지 않는다', () async {
      when(() => mockService.fetchPage(1, filter: any(named: 'filter')))
          .thenAnswer((_) => Completer<NotificationPage>().future);
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenAnswer((_) async => throw Exception('network'));
      unawaited(notifier.loadMore());
      final shown = <bool>[];
      notifier.addListener(() => shown.add(notifier.isLoadingMore));

      await notifier.refreshSilently(force: true);

      expect(shown.last, false);
    });

    test('새 알림이 도착해 밀려도 같은 알림이 두 번 나오지 않는다', () async {
      server.insertAll(0, [_item(52), _item(51)]);

      await loadAll();

      expect(notifier.items.map((n) => n.id), [for (var id = 50; id > 0; id--) id]);
    });

    test('많이 지워 화면을 못 채우면 다음 알림을 이어서 불러온다', () async {
      for (final item in notifier.items.take(11).toList()) {
        notifier.removeLocally(item);
      }
      await pumpEventQueue();

      expect(notifier.items.length, 29);
    });
  });

  group('삭제 대기 중 필터 변경', () {
    setUp(() async {
      when(() => mockService.fetchPage(0, filter: NotificationFilter.all))
          .thenAnswer((_) async => _page([_item(1), _item(2)]));
      when(() => mockService.fetchPage(0, filter: NotificationFilter.cert))
          .thenAnswer((_) async => _page([_item(10)]));
      await notifier.load();
    });

    test('개별 삭제를 취소해도 다른 필터 목록에 끼어들지 않는다', () async {
      final item = notifier.items.first;
      notifier.removeLocally(item);
      notifier.setFilter(NotificationFilter.cert);
      await pumpEventQueue();

      notifier.undoDismiss(item);
      await pumpEventQueue();

      expect(notifier.items.map((n) => n.id), [10]);
    });

    test('전체 삭제 대기 중 개별 삭제가 실패하면 취소할 때 함께 되돌린다', () async {
      when(() => mockService.delete(1)).thenThrow(Exception('network'));
      final item = notifier.items.first;
      notifier.removeLocally(item);
      notifier.removeAllLocally();

      await notifier.confirmDismiss(item);
      expect(notifier.items, isEmpty);

      notifier.undoDeleteAll();
      expect(notifier.items.map((n) => n.id), [1, 2]);
    });

    test('전체 삭제 대기 중 조회가 실패했어도 취소하면 목록을 보여준다', () async {
      notifier.removeAllLocally();
      when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
          .thenThrow(Exception('network'));
      await notifier.load();
      expect(notifier.hasError, true);

      notifier.undoDeleteAll();

      expect(notifier.hasError, false);
      expect(notifier.items.map((n) => n.id), [1, 2]);
    });

    test('전체 삭제 대기 중에는 다른 필터에서도 숨기고, 취소하면 다시 보여준다', () async {
      notifier.removeAllLocally();
      notifier.setFilter(NotificationFilter.cert);
      await pumpEventQueue();
      expect(notifier.items, isEmpty);

      notifier.undoDeleteAll();
      await pumpEventQueue();

      expect(notifier.items.map((n) => n.id), [10]);
    });
  });

  test('모두 읽음 저장에 실패하면 false를 돌려주고 안 읽음으로 되돌린다', () async {
    when(() => mockService.fetchPage(0, filter: any(named: 'filter')))
        .thenAnswer((_) async => _page([_item(1), _item(2, read: true)]));
    when(() => mockService.markAllRead()).thenThrow(Exception('network'));
    await notifier.load();

    expect(await notifier.markAllRead(), false);

    expect(notifier.items.map((n) => n.read), [false, true]);
  });
}
