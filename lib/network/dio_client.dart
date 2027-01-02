import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../auth/token_store.dart';
import '../common/util/dio_error_helper.dart';
import '../common/util/forced_refresh.dart';
import '../common/util/request_scope.dart';
import '../common/util/response_parsing.dart';
import '../config.dart' as app_config;
import 'api_cache_policy.dart';
import 'api_cache_store.dart';
import 'api_error_code.dart';
import 'performance_interceptor.dart';
import 'token_refresher.dart';

extension ResponseListExt on Response {
  /// 순수 배열/Spring Page(`content`) 어느 쪽이든 안전하게 모델 리스트로 변환.
  List<T> toModelList<T>(T Function(Map<String, dynamic>) fromJson) =>
      extractJsonList(data)
          .map((e) => fromJson(e as Map<String, dynamic>))
          .toList();
}

/// 응답을 캐시에 저장하거나 캐시로 폴백해도 되는 요청인지.
bool _isCacheable(RequestOptions options) =>
    options.method == 'GET' && options.extra[skipCacheExtraKey] != true;

/// 요청을 보낼 때의 [ApiCacheStore.revision]을 담는 `RequestOptions.extra` 키.
const _cacheRevisionKey = '_cacheRevision';

/// 사용자가 최신화를 요청한 GET인지 표시하는 `RequestOptions.extra` 키.
const _forcedKey = '_forced';

/// 서버에 닿지 못했거나 서버 오류라 저장된 값으로 대신한 응답에 붙는 `Response.extra` 키.
const staleFallbackExtraKey = 'staleFallback';

/// 성공 응답을 캐시에 반영한다 — 조회는 저장하고, 변경은 관련 캐시를 지운다.
Future<void> _updateCache(Response response) async {
  final options = response.requestOptions;
  final url = options.uri.toString();
  if (options.method != 'GET') {
    await ApiCacheStore.invalidateFor(url);
  } else if (_isCacheable(options) && response.statusCode == 200) {
    await ApiCacheStore.put(
      url,
      response.data,
      requestedAt: options.extra[_cacheRevisionKey] as int?,
    );
  }
}

// 사용자가 화면에서 기다리는 요청 — 페스티벌 현장 저신호에서 빨리 포기하고 캐시로
// 폴백하도록 짧게 둔다.
const _foregroundConnectTimeout = Duration(seconds: 5);
const _foregroundReceiveTimeout = Duration(seconds: 12);

// 토큰 갱신과 백그라운드 캐시 갱신 — 화면을 막지 않거나 실패의 대가가 커서 더 기다린다.
const _patientConnectTimeout = Duration(seconds: 10);
const _patientReceiveTimeout = Duration(seconds: 20);

/// per-request Authorization이 이미 있으면 덮어쓰지 않음 (예: 카카오 액세스 토큰)
Future<void> _attachJwtIfAbsent(RequestOptions options) async {
  if (options.headers.containsKey('Authorization')) return;
  final jwt = await TokenStore.readAccessToken();
  if (jwt != null && jwt.isNotEmpty) {
    options.headers['Authorization'] = 'Bearer $jwt';
  }
}

/// dio.interceptors 등록 순서 (중요 — 순서를 바꾸면 인증/캐시 흐름이 조용히 깨짐):
/// 1. [_AuthAndSwrInterceptor] — JWT 첨부, SWR 캐시 즉시 반환(요청 단축), 401 리프레시
/// 2. [_ResponseCacheInterceptor] — 응답 캐시 저장/무효화, 오프라인 폴백
/// 3. [PerformanceInterceptor] — 실제 네트워크 응답시간 측정 (SWR로 단축된
///    요청까지 측정하면 안 되므로 반드시 1번 뒤에 위치)
class DioClient {
  DioClient._();

  /// 리프레시 토큰도 만료됐을 때 호출 → 로그인 화면으로 이동
  /// Kakao/Firebase 로그아웃까지 포함한 비동기 정리이므로 완료를 기다려야
  /// 다음 로그인 시도(예: 자동 로그인 직후 사용자가 바로 재로그인)와 경쟁하지 않음
  static Future<void> Function()? onSessionExpired;

  /// 계정 정지(403 USER_BANNED) 시 호출 → 안내 다이얼로그 표시 후 로그아웃.
  /// [onSessionExpired]와 마찬가지로 비동기 정리(다이얼로그 + 로그아웃)를
  /// 포함하므로 완료를 기다릴 수 있도록 Future 반환 타입으로 통일.
  static Future<void> Function()? onUserBanned;

  /// 나이 확인 미완료(403 AGE_VERIFICATION_REQUIRED) 응답 시 호출 → 나이 확인 화면으로 유도.
  /// 서버는 GET /users/me 외 인증 요청을 모두 이 코드로 막으므로, 갱신 흐름을 벗어난
  /// 화면에서 커뮤니티 API를 호출한 경우에도 라우팅이 게이트로 돌아가게 한다.
  static Future<void> Function()? onAgeVerificationRequired;

  /// 인터셉터 없이 토큰 갱신/재시도에만 사용하는 내부 Dio
  static final Dio _plainDio = Dio(BaseOptions(
    baseUrl: app_config.baseUrl,
    connectTimeout: _patientConnectTimeout,
    receiveTimeout: _patientReceiveTimeout,
  ));

  static TokenRefresher _tokenRefresher = _createTokenRefresher();

  static TokenRefresher _createTokenRefresher({
    Duration rateLimitCooldown = TokenRefresher.defaultRateLimitCooldown,
  }) =>
      TokenRefresher(
        dio: _plainDio,
        onSessionEnded: ({required banned}) async {
          await (banned ? onUserBanned : onSessionExpired)?.call();
        },
        rateLimitCooldown: rateLimitCooldown,
      );

  /// 로그인으로 새 토큰을 저장했을 때 호출 — 이전 세션의 만료 정리 가드를 해제한다.
  static void markSessionStarted() => _tokenRefresher.markSessionStarted();

  @visibleForTesting
  static void resetForTesting({
    String? plainDioBaseUrl,
    Duration refreshCooldown = TokenRefresher.defaultRateLimitCooldown,
  }) {
    _tokenRefresher = _createTokenRefresher(rateLimitCooldown: refreshCooldown);
    if (plainDioBaseUrl != null) {
      _plainDio.options.baseUrl = plainDioBaseUrl;
    }
  }

  /// 캐시 제공 후 백그라운드에서 실제 요청으로 캐시 갱신.
  /// `refresh` 플래그로 SWR 단축을 건너뛰어 재귀를 막고, 일반 요청과 같은 인터셉터를
  /// 타게 해 액세스 토큰이 만료됐을 때도 갱신 후 캐시가 채워지게 한다.
  static Future<void> _bgRefresh(RequestOptions options) async {
    try {
      await dio.get(
        options.path,
        queryParameters: options.queryParameters,
        // 화면을 떠나도 캐시는 채워지도록 화면의 취소 토큰을 물려받지 않는다
        cancelToken: CancelToken(),
        options: Options(
          extra: const {'refresh': true},
          connectTimeout: _patientConnectTimeout,
          receiveTimeout: _patientReceiveTimeout,
        ),
      );
    } catch (_) {}
  }

  static final Dio dio = Dio(
    BaseOptions(
      baseUrl: app_config.baseUrl,
      connectTimeout: _foregroundConnectTimeout,
      receiveTimeout: _foregroundReceiveTimeout,
      contentType: 'application/json',
    ),
  )..interceptors.add(_AuthAndSwrInterceptor())
   ..interceptors.add(_ResponseCacheInterceptor())
   ..interceptors.add(PerformanceInterceptor());
}

/// 등록 순서 1번 — JWT 첨부, SWR 캐시 즉시 반환, 401이면 [TokenRefresher]로
/// 토큰을 마련해 재시도.
class _AuthAndSwrInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    // 토큰을 읽기 전에 기록한다 — 읽는 사이 로그아웃되면 이전 계정의 응답이
    // 되므로 저장되지 않아야 한다.
    options.extra[_cacheRevisionKey] = ApiCacheStore.revision;
    await _attachJwtIfAbsent(options);

    // 화면 dispose 시 취소되도록 Zone에 연결된 CancelToken을 부착.
    // 조회(GET)에만 적용한다 — mutation이 스코프 안에서 화면 이탈로 취소되면
    // 서버 상태가 불완전하게 남을 수 있음. (명시적으로 넘긴 cancelToken은 존중)
    if (options.method == 'GET') {
      options.cancelToken ??= ambientCancelToken;
    }

    // SWR: GET 요청에 최근 저장된 캐시가 있으면 즉시 반환 + 백그라운드 갱신
    // 첫 방문(캐시 없음)이나 오프라인 fallback은 _ResponseCacheInterceptor가 처리
    // 단, 사용자가 명시적으로 최신화를 요청한 흐름(withForcedRefresh)이나
    // per-request로 refresh 플래그를 준 경우엔 캐시를 건너뛰고 실제 네트워크로 나감
    final forced = isForcedRefreshZone ||
        options.extra['refresh'] == true ||
        options.extra[skipCacheExtraKey] == true;
    options.extra[_forcedKey] = forced;
    if (options.method == 'GET' && !forced) {
      final cached = ApiCacheStore.getInstantSync(options.uri.toString());
      if (cached != null) {
        unawaited(DioClient._bgRefresh(options));
        return handler.resolve(Response(
          requestOptions: options,
          data: cached,
          statusCode: 200,
          extra: const {'fromCache': true},
        ));
      }
    }

    handler.next(options);
  }

  @override
  void onError(DioException error, ErrorInterceptorHandler handler) async {
    switch (error.response?.statusCode) {
      case 403:
        await _notifyForbidden(error);
        handler.next(error);
      case 401:
        final token = await DioClient._tokenRefresher
            .tokenForRetry(error.requestOptions);
        if (token == null) return handler.next(error);
        await _retryWithToken(error, handler, token);
      default:
        handler.next(error);
    }
  }

  /// 앱 전체의 안내가 필요한 403(계정 정지, 나이 확인 미완료)을 알린다.
  Future<void> _notifyForbidden(DioException error) async {
    if (ApiErrorCode.isForbiddenWith(error, ApiErrorCode.userBanned)) {
      // 호출부가 직접 안내하는 요청(로그인 토큰 교환)이면 다이얼로그를 띄우지
      // 않는다 — 같은 안내가 두 번 나온다.
      if (error.requestOptions.extra[handlesUserBanExtraKey] != true) {
        await DioClient.onUserBanned?.call();
      }
    } else if (ApiErrorCode.isForbiddenWith(
        error, ApiErrorCode.ageVerificationRequired)) {
      await DioClient.onAgeVerificationRequired?.call();
    }
  }

  /// 새 액세스 토큰으로 헤더를 갱신해 원래 요청을 재시도한다.
  Future<void> _retryWithToken(
    DioException error,
    ErrorInterceptorHandler handler,
    String newToken,
  ) async {
    final opts = error.requestOptions;
    opts.headers['Authorization'] = 'Bearer $newToken';
    try {
      final response = await DioClient._plainDio.fetch(opts);
      // _plainDio는 인터셉터가 없어 _ResponseCacheInterceptor를 안 타므로
      // 여기서 직접 캐시에 반영한다 (조회 저장·변경 시 무효화)
      await _updateCache(response);
      handler.resolve(response);
    } on DioException catch (retryErr) {
      handler.next(retryErr);
    }
  }
}

/// 등록 순서 2번 — 응답 캐시 저장/무효화, 오프라인 폴백.
/// 반드시 [_AuthAndSwrInterceptor] 뒤에 등록되어야 함: SWR 단축 응답은 이미
/// 캐시된 데이터이므로 여기서 다시 저장할 필요가 없고, 이 인터셉터는 실제
/// 네트워크 응답에 대해서만 캐시 쓰기/무효화를 수행한다.
class _ResponseCacheInterceptor extends Interceptor {
  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) async {
    await _updateCache(response);
    handler.next(response);
  }

  @override
  void onError(DioException error, ErrorInterceptorHandler handler) async {
    // 바로 보여줄 캐시가 없어 서버에 물었는데 실패했을 때 → 저장된 값으로 복구
    if (_canUseStored(error) && _isCacheable(error.requestOptions)) {
      final url = error.requestOptions.uri.toString();
      final cached = await ApiCacheStore.get(url);
      if (cached != null) {
        return handler.resolve(Response(
          requestOptions: error.requestOptions,
          data: cached,
          statusCode: 200,
          extra: const {'fromCache': true, staleFallbackExtraKey: true},
        ));
      }
    }
    handler.next(error);
  }

  /// 오프라인이면 늘 저장된 값을 쓴다. 서버 오류(5xx)일 때는 오래됐다는 이유로 미뤄 둔
  /// 목록만 쓰되, 사용자가 직접 새로고침했다면 실패를 알린다.
  bool _canUseStored(DioException error) {
    if (isOffline(error)) return true;
    final options = error.requestOptions;
    return (error.response?.statusCode ?? 0) >= 500 &&
        options.extra[_forcedKey] != true &&
        ApiCachePolicy.hasInstantLimit(options.uri.toString());
  }
}
