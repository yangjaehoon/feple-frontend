import 'dart:io';
import 'package:feple/network/api_cache_store.dart';
import 'package:feple/network/dio_client.dart';
import 'package:feple/service/festival_interaction_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mock_web_server/mock_web_server.dart';

void main() {
  final server = MockWebServer();
  final service = FestivalInteractionService();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => null,
    );
    HttpOverrides.global = null;
    await server.start();
    DioClient.dio.options.baseUrl = 'http://127.0.0.1:${server.port}';
  });

  setUp(() => ApiCacheStore.clearForTesting());

  tearDownAll(() => server.shutdown());

  group('FestivalInteractionService', () {
    test('isLiked returns true', () async {
      server.enqueue(
        body: 'true',
        headers: {'Content-Type': 'application/json'},
      );

      expect(await service.isLiked(1), true);
    });

    test('isLiked returns false', () async {
      server.enqueue(
        body: 'false',
        headers: {'Content-Type': 'application/json'},
      );

      expect(await service.isLiked(1), false);
    });

    test('isAttending returns true', () async {
      server.enqueue(
        body: 'true',
        headers: {'Content-Type': 'application/json'},
      );

      expect(await service.isAttending(1), true);
    });

    test('isAttending returns false', () async {
      server.enqueue(
        body: 'false',
        headers: {'Content-Type': 'application/json'},
      );

      expect(await service.isAttending(1), false);
    });

    test('like는 아직 찜하지 않았으면 찜한다', () async {
      final before = server.requestCount;
      server.enqueue(body: 'false', headers: {'Content-Type': 'application/json'});
      server.enqueue(body: 'true', headers: {'Content-Type': 'application/json'});

      await service.like(1);

      expect(server.requestCount - before, 2);
    });

    test('like는 이미 찜했으면 토글하지 않는다 - 저장된 옛 응답은 믿지 않는다', () async {
      final baseUrl = DioClient.dio.options.baseUrl;
      await ApiCacheStore.put('$baseUrl/festivals/1/liked', false);
      await ApiCacheStore.put('$baseUrl/users/1/liked-festivals', []);
      final before = server.requestCount;
      server.enqueue(body: 'true', headers: {'Content-Type': 'application/json'});

      await service.like(1);

      expect(server.requestCount - before, 1);
      // 찜하기 전에 저장된 목록이 남으면 홈에 방금 찜한 항목이 빠진다
      expect(ApiCacheStore.getSync('$baseUrl/festivals/1/liked'), isNull);
      expect(ApiCacheStore.getSync('$baseUrl/users/1/liked-festivals'), isNull);
    });

    test('like가 기존 찜을 취소해 버렸으면 다시 찜한다', () async {
      final before = server.requestCount;
      const json = {'Content-Type': 'application/json'};
      server.enqueue(body: 'false', headers: json); // 만료된 토큰이라 비회원 응답
      server.enqueue(body: 'false', headers: json); // 토글 결과: 찜이 취소됨
      server.enqueue(body: 'true', headers: json);

      await service.like(1);

      expect(server.requestCount - before, 3);
    });

    test('toggleLike completes normally', () async {
      server.enqueue(httpCode: 200);

      await expectLater(service.toggleLike(1), completes);
    });

    test('toggleAttending completes normally', () async {
      server.enqueue(httpCode: 200);

      await expectLater(service.toggleAttending(1), completes);
    });
  });
}
