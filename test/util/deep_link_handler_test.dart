import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:feple/app.dart';
import 'package:feple/common/util/deep_link_handler.dart';
import 'package:feple/injection.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/service/festival_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockAppLinks extends Mock implements AppLinks {}

class MockFestivalService extends Mock implements FestivalService {}

class _RecordingObserver extends NavigatorObserver {
  int pushCount = 0;

  @override
  void didPush(Route route, Route? previousRoute) => pushCount++;
}

void main() {
  late MockFestivalService festivalService;
  late StreamController<Uri> links;
  late _RecordingObserver observer;
  late DeepLinkHandler handler;
  late bool canNavigate;

  setUp(() {
    canNavigate = true;
    festivalService = MockFestivalService();
    if (sl.isRegistered<FestivalService>()) sl.unregister<FestivalService>();
    sl.registerSingleton<FestivalService>(festivalService);
    when(() => festivalService.fetchById(10)).thenAnswer(
      (_) async => FestivalModel(
        id: 10,
        title: 'festival',
        description: 'desc',
        location: 'seoul',
        startDate: '2026-01-01',
        endDate: '2026-01-02',
        posterUrl: 'https://example.com/poster.jpg',
      ),
    );

    links = StreamController<Uri>();
    final appLinks = MockAppLinks();
    when(() => appLinks.uriLinkStream).thenAnswer((_) => links.stream);
    observer = _RecordingObserver();
    handler = DeepLinkHandler(appLinks: appLinks);
  });

  tearDown(() {
    handler.dispose();
    unawaited(links.close());
    sl.unregister<FestivalService>();
  });

  Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(MaterialApp(
        navigatorKey: App.navigatorKey,
        navigatorObservers: [observer],
        home: const SizedBox(),
      ));

  // 꺼진 앱이 링크로 열리면 번역을 읽는 동안 Navigator가 아직 없다.
  testWidgets('화면이 준비되기 전에 온 링크도 준비된 뒤 해당 화면을 연다', (tester) async {
    handler.init(ready: Future.value(), canNavigate: () => canNavigate);
    await tester.pumpWidget(const SizedBox());
    links.add(Uri.parse('feple://festival/10'));
    await tester.pump();
    await tester.pump();
    expect(App.navigatorKey.currentState, isNull);

    await pumpApp(tester);
    await tester.idle();

    expect(observer.pushCount, 2, reason: '첫 화면 + 링크 화면');
  });

  testWidgets('실행 중에 온 링크는 바로 해당 화면을 연다', (tester) async {
    handler.init(ready: Future.value(), canNavigate: () => canNavigate);
    await pumpApp(tester);
    observer.pushCount = 0;

    links.add(Uri.parse('feple://festival/10'));
    await tester.idle();

    expect(observer.pushCount, 1);
  });

  testWidgets('시작 준비가 끝난 뒤에 열고, 그 사이 온 링크는 마지막 것만 연다', (tester) async {
    final ready = Completer<void>();
    handler.init(ready: ready.future, canNavigate: () => canNavigate);
    await pumpApp(tester);
    observer.pushCount = 0;

    links.add(Uri.parse('feple://festival/11'));
    links.add(Uri.parse('feple://festival/10'));
    await tester.idle();
    expect(observer.pushCount, 0);

    ready.complete();
    await tester.idle();
    expect(observer.pushCount, 1);
    verify(() => festivalService.fetchById(10)).called(1);
    verifyNever(() => festivalService.fetchById(11));
  });

  testWidgets('먼저 누른 링크가 늦게 불러와져도 나중 링크 위에 열지 않는다', (tester) async {
    final slow = Completer<FestivalModel>();
    when(() => festivalService.fetchById(11)).thenAnswer((_) => slow.future);
    handler.init(ready: Future.value(), canNavigate: () => canNavigate);
    await pumpApp(tester);
    observer.pushCount = 0;

    links.add(Uri.parse('feple://festival/11'));
    await tester.idle();
    verify(() => festivalService.fetchById(11)).called(1);
    links.add(Uri.parse('feple://festival/10'));
    await tester.idle();
    expect(observer.pushCount, 1);

    slow.complete(await festivalService.fetchById(10));
    await tester.idle();
    expect(observer.pushCount, 1);
  });

  testWidgets('점검·강제 업데이트 화면 위에는 열지 않는다', (tester) async {
    canNavigate = false;
    handler.init(ready: Future.value(), canNavigate: () => canNavigate);
    await pumpApp(tester);
    observer.pushCount = 0;

    links.add(Uri.parse('feple://festival/10'));
    await tester.idle();

    expect(observer.pushCount, 0);
  });

  testWidgets('모르는 링크는 무시한다', (tester) async {
    handler.init(ready: Future.value(), canNavigate: () => canNavigate);
    await pumpApp(tester);
    observer.pushCount = 0;

    links.add(Uri.parse('feple://unknown/10'));
    links.add(Uri.parse('kakao123://festival/10'));
    links.add(Uri.parse('feple://festival/abc'));
    await tester.idle();

    expect(observer.pushCount, 0);
    verifyNever(() => festivalService.fetchById(any()));
  });
}
