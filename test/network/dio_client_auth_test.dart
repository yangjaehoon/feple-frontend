import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:feple/network/api_cache_store.dart';
import 'package:feple/network/dio_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mock_web_server/mock_web_server.dart';

import 'wait_until.dart';

/// 401 → 토큰 갱신 인터셉터 흐름 검증. 특히 "갱신 요청이 일시적으로 실패(5xx·
/// 타임아웃)했을 때 세션을 유지하는지" — 예전엔 모든 실패를 강제 로그아웃으로
/// 처리했다.
void main() {
  final server = MockWebServer();
  final secureStore = <String, String>{};
  // 이 키를 읽거나 쓰면 보안 저장소가 일시적으로 실패한 것처럼 예외를 던진다
  String? failingKey;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args =
            (call.arguments as Map?)?.cast<String, dynamic>() ?? const {};
        if (failingKey != null && args['key'] == failingKey) {
          throw PlatformException(code: 'storage-unavailable');
        }
        switch (call.method) {
          case 'read':
            return secureStore[args['key'] as String];
          case 'write':
            secureStore[args['key'] as String] = args['value'] as String;
            return null;
          case 'delete':
            secureStore.remove(args['key'] as String);
            return null;
          case 'deleteAll':
            secureStore.clear();
            return null;
          case 'readAll':
            return Map<String, String>.from(secureStore);
          case 'containsKey':
            return secureStore.containsKey(args['key'] as String);
        }
        return null;
      },
    );
    HttpOverrides.global = null;
    await server.start();
    final base = 'http://127.0.0.1:${server.port}';
    DioClient.dio.options.baseUrl = base;
    DioClient.resetForTesting(plainDioBaseUrl: base);
  });

  setUp(() {
    failingKey = null;
    ApiCacheStore.clearForTesting();
    DioClient.resetForTesting();
    DioClient.onSessionExpired = null;
    DioClient.onUserBanned = null;
    secureStore
      ..clear()
      ..['accessToken'] = 'old-access'
      ..['refreshToken'] = 'valid-refresh';
  });

  tearDownAll(() => server.shutdown());

  Map<String, String> jsonHeaders() => {'Content-Type': 'application/json'};

  test('갱신 요청이 5xx면 세션을 유지하고 원래 401을 전파한다', () async {
    server.enqueue(httpCode: 401); // 최초 요청
    server.enqueue(httpCode: 503); // /auth/refresh — 일시적 실패
    var sessionExpiredCalls = 0;
    DioClient.onSessionExpired = () async => sessionExpiredCalls++;

    await expectLater(
      DioClient.dio.get('/protected-a'),
      throwsA(isA<DioException>().having(
        (e) => e.response?.statusCode,
        'statusCode',
        401,
      )),
    );

    expect(sessionExpiredCalls, 0);
    expect(secureStore['refreshToken'], 'valid-refresh');
    expect(secureStore['accessToken'], 'old-access');
  });

  test('갱신 요청이 401이면 토큰을 지우고 onSessionExpired를 한 번 호출한다', () async {
    server.enqueue(httpCode: 401);
    server.enqueue(httpCode: 401); // /auth/refresh — 진짜 거부
    var sessionExpiredCalls = 0;
    DioClient.onSessionExpired = () async => sessionExpiredCalls++;

    await expectLater(
      DioClient.dio.get('/protected-b'),
      throwsA(isA<DioException>()),
    );

    expect(sessionExpiredCalls, 1);
    expect(secureStore['refreshToken'], isNull);
    expect(secureStore['accessToken'], isNull);
  });

  test('갱신 성공 시 새 토큰을 저장하고 원래 요청을 재시도한다', () async {
    server.enqueue(httpCode: 401);
    server.enqueue(
      body: '{"accessToken":"new-access","refreshToken":"new-refresh"}',
      headers: jsonHeaders(),
    );
    server.enqueue(body: '{"ok":true}', headers: jsonHeaders());

    final res = await DioClient.dio.get('/protected-c');

    expect(res.data['ok'], true);
    expect(secureStore['accessToken'], 'new-access');
    expect(secureStore['refreshToken'], 'new-refresh');
  });

  test('갱신 요청이 429면 세션을 유지한다 (IP 단위 요청 한도는 토큰 만료가 아님)', () async {
    server.enqueue(httpCode: 401);
    server.enqueue(httpCode: 429); // /auth/refresh — 요청 한도 초과
    var sessionExpiredCalls = 0;
    DioClient.onSessionExpired = () async => sessionExpiredCalls++;

    await expectLater(
      DioClient.dio.get('/protected-d'),
      throwsA(isA<DioException>()),
    );

    expect(sessionExpiredCalls, 0);
    expect(secureStore['refreshToken'], 'valid-refresh');
  });

  test('세션 만료 뒤 새 세션이 시작되면 다시 토큰을 갱신한다', () async {
    // 1) 첫 세션 만료
    server.enqueue(httpCode: 401);
    server.enqueue(httpCode: 401); // /auth/refresh — 거부
    DioClient.onSessionExpired = () async {};
    await expectLater(
      DioClient.dio.get('/protected-e'),
      throwsA(isA<DioException>()),
    );

    // 2) 재로그인 — 새 토큰 저장 + 가드 해제
    secureStore
      ..['accessToken'] = 'relogin-access'
      ..['refreshToken'] = 'relogin-refresh';
    DioClient.markSessionStarted();

    // 3) 새 세션의 액세스 토큰 만료 → 갱신 후 재시도돼야 한다
    server.enqueue(httpCode: 401);
    server.enqueue(
      body: '{"accessToken":"new-access","refreshToken":"new-refresh"}',
      headers: jsonHeaders(),
    );
    server.enqueue(body: '{"ok":true}', headers: jsonHeaders());

    final res = await DioClient.dio.get('/protected-f');

    expect(res.data['ok'], true);
    expect(secureStore['accessToken'], 'new-access');
  });

  test('403 USER_BANNED면 onUserBanned를 호출한다', () async {
    server.enqueue(
      httpCode: 403,
      body: '{"code":"USER_BANNED","error":"Forbidden"}',
      headers: jsonHeaders(),
    );
    var bannedCalls = 0;
    DioClient.onUserBanned = () async => bannedCalls++;

    await expectLater(
      DioClient.dio.get('/protected-g'),
      throwsA(isA<DioException>()),
    );

    expect(bannedCalls, 1);
  });

  test('갱신 요청이 403 USER_BANNED면 만료 대신 정지 안내로 끝낸다', () async {
    server.enqueue(httpCode: 401);
    server.enqueue(
      httpCode: 403,
      body: '{"code":"USER_BANNED"}',
      headers: jsonHeaders(),
    ); // /auth/refresh — 정지 계정
    var sessionExpiredCalls = 0;
    var bannedCalls = 0;
    DioClient.onSessionExpired = () async => sessionExpiredCalls++;
    DioClient.onUserBanned = () async => bannedCalls++;

    await expectLater(
      DioClient.dio.get('/protected-h'),
      throwsA(isA<DioException>()),
    );

    expect(bannedCalls, 1);
    expect(sessionExpiredCalls, 0);
    expect(secureStore['refreshToken'], isNull);
  });

  test('갱신이 429를 받으면 대기 시간 동안 갱신을 다시 시도하지 않는다', () async {
    server.enqueue(httpCode: 401);
    server.enqueue(httpCode: 429); // /auth/refresh
    server.enqueue(httpCode: 401); // 대기 중의 다음 요청 — 갱신 없이 그대로 전파돼야 함
    var sessionExpiredCalls = 0;
    DioClient.onSessionExpired = () async => sessionExpiredCalls++;

    await expectLater(
      DioClient.dio.get('/protected-i'),
      throwsA(isA<DioException>()),
    );
    final requestsBefore = server.requestCount;

    await expectLater(
      DioClient.dio.get('/protected-j'),
      throwsA(isA<DioException>().having(
        (e) => e.response?.statusCode,
        'statusCode',
        401,
      )),
    );

    // 원래 요청 1건만 나가고 /auth/refresh는 다시 호출되지 않는다.
    expect(server.requestCount - requestsBefore, 1);
    expect(sessionExpiredCalls, 0);
    expect(secureStore['refreshToken'], 'valid-refresh');
  });

  test('429 대기 시간이 지나면 다시 갱신한다', () async {
    DioClient.resetForTesting(refreshCooldown: Duration.zero);
    server.enqueue(httpCode: 401);
    server.enqueue(httpCode: 429); // /auth/refresh
    await expectLater(
      DioClient.dio.get('/protected-k'),
      throwsA(isA<DioException>()),
    );

    server.enqueue(httpCode: 401);
    server.enqueue(
      body: '{"accessToken":"new-access","refreshToken":"new-refresh"}',
      headers: jsonHeaders(),
    );
    server.enqueue(body: '{"ok":true}', headers: jsonHeaders());

    final res = await DioClient.dio.get('/protected-l');

    expect(res.data['ok'], true);
    expect(secureStore['accessToken'], 'new-access');
  });

  void enqueueRefreshAndRetry(String retryBody) {
    server.enqueue(httpCode: 401);
    server.enqueue(
      body: '{"accessToken":"new-access","refreshToken":"new-refresh"}',
      headers: jsonHeaders(),
    );
    server.enqueue(body: retryBody, headers: jsonHeaders());
  }

  test('캐시로 답한 뒤 백그라운드 갱신이 401이면 토큰을 갱신하고 캐시를 채운다', () async {
    final url = '${DioClient.dio.options.baseUrl}/protected-m';
    await ApiCacheStore.put(url, {'v': 1});
    enqueueRefreshAndRetry('{"v":2}');

    final res = await DioClient.dio.get('/protected-m');
    expect(res.data['v'], 1);

    await waitUntil(() => ApiCacheStore.getSync(url)['v'] == 2);
    expect(secureStore['accessToken'], 'new-access');
  });

  test('토큰 갱신 뒤 재시도한 변경 요청도 관련 캐시를 지운다', () async {
    final url = '${DioClient.dio.options.baseUrl}/posts/3';
    await ApiCacheStore.put(url, {'likeCount': 0});
    enqueueRefreshAndRetry('{}');

    await DioClient.dio.post('/posts/3/like');

    expect(ApiCacheStore.getSync(url), isNull);
  });

  test('조회 중에 로그아웃으로 캐시가 비워지면 늦은 응답을 저장하지 않는다', () async {
    final url = '${DioClient.dio.options.baseUrl}/protected-n';
    final before = server.requestCount;
    server.enqueue(
      body: '{"v":1}',
      headers: jsonHeaders(),
      delay: const Duration(milliseconds: 200),
    );

    final pending = DioClient.dio.get('/protected-n');
    await waitUntil(() => server.requestCount > before);
    await ApiCacheStore.clearAll();
    await pending;

    expect(ApiCacheStore.getSync(url), isNull);
  });

  test('이미 갱신된 토큰이 있으면 다시 갱신하지 않고 그 토큰으로 재시도한다', () async {
    server.enqueue(httpCode: 401); // 옛 토큰으로 나간 요청의 늦은 401
    server.enqueue(body: '{"ok":true}', headers: jsonHeaders()); // 재시도
    final before = server.requestCount;

    final res = await DioClient.dio.get(
      '/protected-o',
      options: Options(headers: {'Authorization': 'Bearer older-access'}),
    );

    expect(res.data['ok'], true);
    expect(server.requestCount - before, 2); // /auth/refresh 없음
    expect(secureStore['refreshToken'], 'valid-refresh');
  });

  test('토큰 갱신 중에 로그아웃하면 새 토큰을 저장하지 않는다', () async {
    final before = server.requestCount;
    var sessionExpiredCalls = 0;
    DioClient.onSessionExpired = () async => sessionExpiredCalls++;
    server.enqueue(httpCode: 401);
    server.enqueue(
      body: '{"accessToken":"new-access","refreshToken":"new-refresh"}',
      headers: jsonHeaders(),
      delay: const Duration(milliseconds: 200),
    );

    final pending = expectLater(
      DioClient.dio.get('/protected-p'),
      throwsA(isA<DioException>()),
    );
    await waitUntil(() => server.requestCount - before == 2); // 갱신 요청 도착
    secureStore.clear(); // 로그아웃
    await pending;

    expect(secureStore, isEmpty);
    expect(sessionExpiredCalls, 0);
  });

  test('보안 저장소를 잠시 못 읽으면 세션을 유지하고 원래 401을 전파한다', () async {
    var sessionExpiredCalls = 0;
    DioClient.onSessionExpired = () async => sessionExpiredCalls++;
    server.enqueue(httpCode: 401);
    failingKey = 'refreshToken';

    await expectLater(
      DioClient.dio.get('/protected-q'),
      throwsA(isA<DioException>().having(
        (e) => e.response?.statusCode,
        'statusCode',
        401,
      )),
    );

    expect(sessionExpiredCalls, 0);
    expect(secureStore['refreshToken'], 'valid-refresh');
  });

  test('다른 계정으로 로그인한 뒤 도착한 이전 계정의 401은 재시도하지 않는다', () async {
    secureStore['accessToken'] = _jwt(sub: 2);
    server.enqueue(httpCode: 401);
    final before = server.requestCount;

    await expectLater(
      DioClient.dio.post(
        '/posts/3/like',
        options: Options(headers: {'Authorization': 'Bearer ${_jwt(sub: 1)}'}),
      ),
      throwsA(isA<DioException>().having(
        (e) => e.response?.statusCode,
        'statusCode',
        401,
      )),
    );

    expect(server.requestCount - before, 1); // 새 계정으로 다시 보내지 않음
  });

  test('토큰 갱신이 거부돼도 그 사이 새로 로그인했으면 새 세션을 끊지 않는다', () async {
    final before = server.requestCount;
    var sessionExpiredCalls = 0;
    DioClient.onSessionExpired = () async => sessionExpiredCalls++;
    server.enqueue(httpCode: 401);
    server.enqueue(httpCode: 400, delay: const Duration(milliseconds: 200));

    final pending = expectLater(
      DioClient.dio.get('/protected-r'),
      throwsA(isA<DioException>()),
    );
    await waitUntil(() => server.requestCount - before == 2); // 갱신 요청 도착
    secureStore
      ..['accessToken'] = 'relogin-access'
      ..['refreshToken'] = 'relogin-refresh';
    await pending;

    expect(sessionExpiredCalls, 0);
    expect(secureStore['refreshToken'], 'relogin-refresh');
  });

  test('동시에 401을 받은 요청들은 갱신을 한 번만 하고 함께 재시도한다', () async {
    var refreshCalls = 0;
    server.dispatcher = (request) async {
      final response = MockResponse()
        ..httpCode = 200
        ..headers = jsonHeaders();
      if (request.uri.path == '/auth/refresh') {
        refreshCalls++;
        return response
          ..body = '{"accessToken":"new-access","refreshToken":"new-refresh"}'
          ..delay = const Duration(milliseconds: 100);
      }
      final authorized =
          request.headers.value('authorization') == 'Bearer new-access';
      return response
        ..httpCode = authorized ? 200 : 401
        ..body = '{"ok":$authorized}';
    };
    addTearDown(() => server.dispatcher = null);

    final responses = await Future.wait([
      for (final id in [1, 2, 3]) DioClient.dio.get('/protected-s/$id'),
    ]);

    expect(responses.map((r) => r.data['ok']), everyElement(true));
    expect(refreshCalls, 1);
  });
}

/// 서명은 검증하지 않으므로 페이로드만 있는 JWT.
String _jwt({required int sub}) {
  final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': '$sub'})));
  return 'header.$payload.signature';
}
