import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:feple/common/util/forced_refresh.dart';
import 'package:feple/common/util/request_scope.dart';
import 'package:feple/network/api_cache_store.dart';
import 'package:feple/network/dio_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mock_web_server/mock_web_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'wait_until.dart';

/// SWR 캐시가 실제로 GET을 단축하는지, 그리고 withForcedRefresh가 그 단축을
/// 우회해 실제 네트워크로 나가는지 — Dio 인터셉터까지 통과하는 통합 검증.
/// (server.requestCount는 서버 수명 동안 누적되므로 델타로 검증한다)
void main() {
  final server = MockWebServer();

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

  Map<String, String> jsonHeaders() => {'Content-Type': 'application/json'};

  test('두 번째 GET은 캐시로 즉시 답하고 백그라운드에서 캐시를 갱신한다', () async {
    final url = '${DioClient.dio.options.baseUrl}/swr-a';
    server.enqueue(body: '{"v":1}', headers: jsonHeaders());
    final first = await DioClient.dio.get('/swr-a');
    expect(first.data['v'], 1);

    server.enqueue(body: '{"v":2}', headers: jsonHeaders());
    final second = await DioClient.dio.get('/swr-a');
    expect(second.data['v'], 1); // 새 응답(2)을 기다리지 않는다

    await waitUntil(() => ApiCacheStore.getSync(url)['v'] == 2);
  });

  test('withForcedRefresh는 캐시를 건너뛰고 실제 요청을 보낸다', () async {
    server.enqueue(body: '{"v":1}', headers: jsonHeaders());
    final before = server.requestCount;
    await DioClient.dio.get('/swr-b'); // 캐시 채움

    server.enqueue(body: '{"v":2}', headers: jsonHeaders());
    final forced = await withForcedRefresh(() => DioClient.dio.get('/swr-b'));

    expect(forced.data['v'], 2); // 캐시(1)가 아니라 새 응답(2)
    expect(server.requestCount - before, 2);
  });

  test('per-request extra.refresh 플래그도 캐시를 건너뛴다', () async {
    server.enqueue(body: '{"v":1}', headers: jsonHeaders());
    final before = server.requestCount;
    await DioClient.dio.get('/swr-c');

    server.enqueue(body: '{"v":9}', headers: jsonHeaders());
    final forced = await DioClient.dio.get(
      '/swr-c',
      options: Options(extra: {'refresh': true}),
    );

    expect(forced.data['v'], 9);
    expect(server.requestCount - before, 2);
  });

  group('skipCache 플래그', () {
    Options skipCache() => Options(extra: {skipCacheExtraKey: true});

    test('캐시가 있어도 서버에 묻고, 응답을 저장하지 않는다', () async {
      final url = '${DioClient.dio.options.baseUrl}/skip-a';
      await ApiCacheStore.put(url, {'v': 1});
      server.enqueue(body: '{"v":2}', headers: jsonHeaders());

      final response =
          await DioClient.dio.get('/skip-a', options: skipCache());

      expect(response.data['v'], 2);
      expect(ApiCacheStore.getSync(url)['v'], 1);
    });

    test('서버에 닿지 못하면 캐시로 폴백하지 않고 실패한다', () async {
      // 아무도 듣지 않는 포트 — 연결이 거부된다
      const url = 'http://127.0.0.1:1/skip-b';
      await ApiCacheStore.put(url, {'v': 1});

      await expectLater(
        DioClient.dio.get(url, options: skipCache()),
        throwsA(isA<DioException>()),
      );
    });
  });

  group('오래된 목록 캐시', () {
    late String url;

    Future<void> putOldNotices() async {
      url = '${DioClient.dio.options.baseUrl}/notices';
      final ts = DateTime.now()
          .subtract(const Duration(days: 1))
          .millisecondsSinceEpoch;
      SharedPreferences.setMockInitialValues({
        'api_cache_$url': jsonEncode({'data': {'v': 1}, 'ts': ts}),
      });
      await ApiCacheStore.init();
    }

    test('10분이 지난 목록은 먼저 보여주지 않고 새 응답을 기다린다', () async {
      await putOldNotices();
      server.enqueue(body: '{"v":2}', headers: jsonHeaders());

      final response = await DioClient.dio.get('/notices');

      expect(response.data['v'], 2);
    });

    test('서버 오류면 저장된 목록으로 대신하고 그 사실을 표시한다', () async {
      await putOldNotices();
      server.enqueue(body: '{}', httpCode: 503, headers: jsonHeaders());

      final response = await DioClient.dio.get('/notices');

      expect(response.data['v'], 1);
      expect(response.extra[staleFallbackExtraKey], isTrue);
    });

    test('직접 새로고침했는데 서버 오류면 실패를 알린다', () async {
      await putOldNotices();
      server.enqueue(body: '{}', httpCode: 503, headers: jsonHeaders());

      await expectLater(
        withForcedRefresh(() => DioClient.dio.get('/notices')),
        throwsA(isA<DioException>()),
      );
    });
  });

  test('withCancelScope의 취소된 토큰이 인터셉터를 통해 요청에 부착된다', () async {
    final token = CancelToken()..cancel('disposed');

    await expectLater(
      withCancelScope(token, () => DioClient.dio.get('/swr-d')),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
  });
}
