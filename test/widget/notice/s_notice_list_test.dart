import 'dart:async';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/theme/custom_theme.dart';
import 'package:feple/common/theme/custom_theme_holder.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/notice_model.dart';
import 'package:feple/model/notice_page.dart';
import 'package:feple/screen/notice/s_notice_list.dart';
import 'package:feple/service/notice_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockNoticeService extends Mock implements NoticeService {}

NoticePage _page(int from, int count, {bool hasNext = false}) => NoticePage(
      notices: [
        for (var id = from; id < from + count; id++)
          NoticeModel(id: id, title: '글 $id', content: ''),
      ],
      hasNext: hasNext,
    );

void main() {
  late MockNoticeService service;

  setUp(() {
    service = MockNoticeService();
    if (sl.isRegistered<NoticeService>()) sl.unregister<NoticeService>();
    sl.registerSingleton<NoticeService>(service);
  });

  tearDown(() => sl.unregister<NoticeService>());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(CustomThemeHolder(
      theme: CustomTheme.light,
      changeTheme: (_) {},
      child: const MaterialApp(home: NoticeListScreen()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('빈 화면에서도 당겨서 새로고침할 수 있다', (tester) async {
    var callCount = 0;
    when(() => service.getNotices(page: 0))
        .thenAnswer((_) async => ++callCount == 1 ? _page(0, 0) : _page(1, 1));
    await pump(tester);

    await tester.fling(find.text('no_notices'.tr()), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('글 1'), findsOneWidget);
  });

  testWidgets('먼저 시작한 조회가 실패해도 나중 조회가 성공하면 목록을 보여준다', (tester) async {
    final first = Completer<NoticePage>();
    final second = Completer<NoticePage>();
    var callCount = 0;
    when(() => service.getNotices(page: 0))
        .thenAnswer((_) => ++callCount == 1 ? first.future : second.future);
    await tester.pumpWidget(CustomThemeHolder(
      theme: CustomTheme.light,
      changeTheme: (_) {},
      child: const MaterialApp(home: NoticeListScreen()),
    ));
    unawaited(tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(callCount, 2);

    first.completeError(Exception('실패'));
    await tester.pump();
    second.complete(_page(1, 1));
    await tester.pumpAndSettle();

    expect(find.text('글 1'), findsOneWidget);
  });

  testWidgets('연결 문제로 상세를 못 열면 연결 오류를 알린다', (tester) async {
    when(() => service.getNotices(page: 0)).thenAnswer((_) async => _page(1, 1));
    when(() => service.getNotice(1)).thenAnswer((_) async => throw DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.connectionError,
        ));
    await pump(tester);

    await tester.tap(find.text('글 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('connection_error'.tr()), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('추가 로드 중에 새로고침하면 옛 다음 페이지를 붙이지 않는다', (tester) async {
    final olderNextPage = Completer<NoticePage>();
    var firstPageCalls = 0;
    when(() => service.getNotices(page: 0)).thenAnswer((_) async =>
        ++firstPageCalls == 1 ? _page(1, 20, hasNext: true) : _page(101, 2));
    when(() => service.getNotices(page: 1))
        .thenAnswer((_) => olderNextPage.future);
    await pump(tester);

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pump();
    verify(() => service.getNotices(page: 1)).called(1);

    unawaited(tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    olderNextPage.complete(_page(21, 3));
    await tester.pumpAndSettle();

    expect(find.text('글 101'), findsOneWidget);
    expect(find.text('글 21'), findsNothing);
  });
}
