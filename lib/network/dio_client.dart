import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../auth/token_store.dart';
import '../common/util/forced_refresh.dart';
import '../common/util/request_scope.dart';
import '../common/util/response_parsing.dart';
import '../config.dart' as app_config;
import 'api_cache_store.dart';
import 'api_error_code.dart';
import 'performance_interceptor.dart';

extension ResponseListExt on Response {
  /// 순수 배열/Spring Page(`content`) 어느 쪽이든 안전하게 모델 리스트로 변환.
  List<T> toModelList<T>(T Function(Map<String, dynamic>) fromJson) =>
      extractJsonList(data)
          .map((e) => fromJson(e as Map<String, dynamic>))
          .toList();
}

bool _isNetworkError(DioException e) {
  return e.response == null &&
      (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.unknown);
}

/// 응답을 캐시에 저장하거나 캐시로 폴백해도 되는 요청인지.
bool _isCacheable(RequestOptions options) =>
    options.method == 'GET' && options.extra[skipCacheExtraKey] != true;

/// 요청을 보낼 때의 [ApiCacheStore.revision]을 담는 `RequestOptions.extra` 키.
const _cacheRevisionKey = '_cacheRevision';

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

const _httpTooManyRequests = 429;

/// refresh 요청 실패가 "일시적"인지(타임아웃·연결오류·요청 한도 초과·서버 5xx)
/// 판단한다. 일시적 실패는 refresh 토큰이 여전히 유효할 수 있으므로 세션을 유지한다.
/// 429는 토큰과 무관한 IP 단위 제한이다 — 공유 IP(CGNAT)에 사람이 몰리는 현장에서
/// 만료로 취급하면 멀쩡한 사용자가 강제 로그아웃된다.
bool _isTransientRefreshFailure(DioException e) {
  if (_isNetworkError(e)) return true;
  final status = e.response?.statusCode;
  return status != null &&
      (status == _httpTooManyRequests || status >= 500);
}

/// 서버가 계정 정지를 알리는 응답인지. 보호된 엔드포인트(JwtAuthenticationFilter)와
/// 로그인·갱신(UserBannedException) 모두 `code: USER_BANNED`로 내려온다.
bool _isUserBannedResponse(Object? data) =>
    ApiErrorCode.matches(data, ApiErrorCode.userBanned);

enum _RefreshResultKind { refreshed, transientFailure, sessionExpired, userBanned }

/// 401 → 토큰 갱신 시도의 결과. 대기 중이던 다른 401 요청들에도 이 값이 전달된다.
class _RefreshResult {
  const _RefreshResult.refreshed(this.token)
      : kind = _RefreshResultKind.refreshed;
  const _RefreshResult.transientFailure()
      : kind = _RefreshResultKind.transientFailure,
        token = null;
  const _RefreshResult.sessionExpired()
      : kind = _RefreshResultKind.sessionExpired,
        token = null;
  const _RefreshResult.userBanned()
      : kind = _RefreshResultKind.userBanned,
        token = null;

  final _RefreshResultKind kind;
  final String? token;
}

const _defaultConnectTimeout = Duration(seconds: 10);
const _defaultReceiveTimeout = Duration(seconds: 20);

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
    connectTimeout: _defaultConnectTimeout,
    receiveTimeout: _defaultReceiveTimeout,
  ));

  // refresh 중복 호출 방지: 진행 중인 refresh가 있으면 완료될 때까지 대기
  static bool _isRefreshing = false;
  static final List<Completer<_RefreshResult>> _refreshWaiters = [];

  // 리프레시 토큰까지 무효일 때의 세션 정리(토큰 삭제 + 로그인 화면 이동)를
  // 동시 다발 401에 대해 한 번만 수행하기 위한 in-flight 가드.
  // 가드가 걸려 있는 동안엔 갱신 자체를 건너뛰므로, 새 세션이 시작될 때
  // [markSessionStarted]로 반드시 풀어야 한다 — 안 풀면 재로그인한 세션의
  // 액세스 토큰이 만료된 뒤 401이 갱신 없이 그대로 새어 나간다.
  static Future<void>? _sessionExpiryInFlight;

  /// 갱신이 429를 받은 뒤 다시 시도하지 않고 기다리는 시간. 서버 갱신 버킷
  /// (TokenRefreshRateLimiter, 10분 30회)이 토큰 하나를 다시 채우는 간격과 맞춘다.
  @visibleForTesting
  static Duration refreshRateLimitCooldown = const Duration(seconds: 20);

  // 갱신이 429를 받으면 [refreshRateLimitCooldown] 동안 갱신을 다시 시도하지 않는다.
  // 요청 한도는 IP 단위라, 401마다 곧장 다시 갱신하면 이미 찬 버킷을 계속 두드려 한도가
  // 풀리지 않는다. 세션과 무관한 제한이라 재로그인([markSessionStarted])으로 풀지 않는다.
  // 기기 시계 변경에 흔들리지 않도록 경과 시간(Stopwatch)으로 잰다.
  static Stopwatch? _sinceRefreshRateLimited;

  static bool get _isRefreshCoolingDown {
    final elapsed = _sinceRefreshRateLimited?.elapsed;
    return elapsed != null && elapsed < refreshRateLimitCooldown;
  }

  /// 로그인으로 새 토큰을 저장했을 때 호출 — 이전 세션의 만료 정리 가드를 해제한다.
  static void markSessionStarted() {
    _sessionExpiryInFlight = null;
  }

  @visibleForTesting
  static void resetForTesting({String? plainDioBaseUrl}) {
    _isRefreshing = false;
    _refreshWaiters.clear();
    _sessionExpiryInFlight = null;
    _sinceRefreshRateLimited = null;
    refreshRateLimitCooldown = const Duration(seconds: 20);
    if (plainDioBaseUrl != null) {
      _plainDio.options.baseUrl = plainDioBaseUrl;
    }
  }

  /// 리프레시 토큰까지 만료됐을 때의 정리. [_sessionExpiryInFlight]로 감싸
  /// 동시 요청들이 이 정리를 중복 실행하지 않도록 한다.
  ///
  /// [banned]면 정지 안내([onUserBanned], 로그아웃 포함)로 끝낸다 — 갱신 단계에서
  /// 정지가 드러난 경우 아무 설명 없이 로그인 화면으로 떨어뜨리지 않기 위해.
  static Future<void> _handleSessionExpiry({bool banned = false}) async {
    try {
      await TokenStore.clear();
      await (banned ? onUserBanned : onSessionExpired)?.call();
    } catch (e) {
      // 정리 실패 시 다음 401에서 재시도할 수 있도록 가드를 해제한다.
      _sessionExpiryInFlight = null;
      debugPrint('[DioClient] session expiry cleanup failed: $e');
    }
  }

  static Future<_RefreshResult> _refreshAccessToken() async {
    final refreshToken = await TokenStore.readRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      return const _RefreshResult.sessionExpired();
    }

    final response = await _plainDio.post(
      '/auth/refresh',
      data: {'refreshToken': refreshToken},
    );
    final newAccessToken = response.data['accessToken'] as String?;
    if (newAccessToken == null) throw Exception('accessToken missing');
    final newRefreshToken = response.data['refreshToken'] as String?;

    // 응답을 기다리는 사이 로그아웃했거나 다른 계정으로 로그인했으면 버린다 —
    // 저장하면 끝난 세션이 되살아나거나 새 세션의 토큰을 덮어쓴다.
    if (await TokenStore.readRefreshToken() != refreshToken) {
      return const _RefreshResult.transientFailure();
    }

    await TokenStore.saveAccessToken(newAccessToken);
    if (newRefreshToken != null) {
      await TokenStore.saveRefreshToken(newRefreshToken);
    }
    return _RefreshResult.refreshed(newAccessToken);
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
          connectTimeout: _defaultConnectTimeout,
          receiveTimeout: _defaultReceiveTimeout,
        ),
      );
    } catch (_) {}
  }

  static final Dio dio = Dio(
    BaseOptions(
      baseUrl: app_config.baseUrl,
      // 페스티벌 현장 저신호 대응: 타임아웃 단축 (이전 10s/20s → 5s/12s)
      // 타임아웃 발생 시 캐시가 더 빨리 반환됨
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 12),
      contentType: 'application/json',
    ),
  )..interceptors.add(_AuthAndSwrInterceptor())
   ..interceptors.add(_ResponseCacheInterceptor())
   ..interceptors.add(PerformanceInterceptor());
}

/// 등록 순서 1번 — JWT 첨부, SWR 캐시 즉시 반환, 401 리프레시.
/// [DioClient]와 같은 파일에 두는 이유: refresh 상태(`_isRefreshing`,
/// `_refreshWaiters`)와 `_plainDio`/`_refreshAccessToken`을 공유해야 함.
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

    // SWR: GET 요청에 메모리 캐시가 있으면 즉시 반환 + 백그라운드 갱신
    // 첫 방문(캐시 없음)이나 오프라인 fallback은 _ResponseCacheInterceptor가 처리
    // 단, 사용자가 명시적으로 최신화를 요청한 흐름(withForcedRefresh)이나
    // per-request로 refresh 플래그를 준 경우엔 캐시를 건너뛰고 실제 네트워크로 나감
    final forced = isForcedRefreshZone ||
        options.extra['refresh'] == true ||
        options.extra[skipCacheExtraKey] == true;
    if (options.method == 'GET' && !forced) {
      final cached = ApiCacheStore.getSync(options.uri.toString());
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
    if (error.response?.statusCode == 403) {
      final data = error.response?.data;
      if (_isUserBannedResponse(data)) {
        // 호출부가 직접 안내하는 요청(로그인 토큰 교환)이면 다이얼로그를 띄우지
        // 않는다 — 같은 안내가 두 번 나온다.
        if (error.requestOptions.extra[handlesUserBanExtraKey] != true) {
          await DioClient.onUserBanned?.call();
        }
      } else if (ApiErrorCode.matches(
          data, ApiErrorCode.ageVerificationRequired)) {
        await DioClient.onAgeVerificationRequired?.call();
      }
      return handler.next(error);
    }

    if (error.response?.statusCode != 401) {
      return handler.next(error);
    }

    // Authorization 헤더 없이 나간 요청의 401은 "이 엔드포인트는 인증이 필요"
    // 라는 뜻일 뿐 세션 문제가 아니다. 저장된 리프레시 토큰도 없으면(= 비로그인
    // 게스트/완전 로그아웃) 토큰 갱신·세션 만료 정리(onSessionExpired → 강제
    // 로그아웃, API 캐시 삭제)를 태우지 않고 원래 401을 그대로 전파한다. 게스트
    // 둘러보기 화면이 실수로 계정 전용 엔드포인트를 호출해도 캐시가 통째로
    // 날아가지 않게 하는 방어선. (헤더는 없지만 리프레시 토큰은 있는 드문
    // 경우엔 아래 정상 갱신 흐름으로 두어 세션 복구 기회를 남긴다.)
    if (!error.requestOptions.headers.containsKey('Authorization')) {
      final hasRefreshToken =
          (await TokenStore.readRefreshToken())?.isNotEmpty ?? false;
      if (!hasRefreshToken) return handler.next(error);
    }

    // 이미 세션 만료 정리가 진행/완료된 상태면 재시도 없이 원래 에러를 전파
    if (DioClient._sessionExpiryInFlight != null) {
      return handler.next(error);
    }

    // 이 요청이 나간 뒤 다른 요청이 이미 토큰을 갱신했으면 그 토큰으로 재시도만 한다.
    final newerToken = await _tokenNewerThan(error.requestOptions);
    if (newerToken != null) {
      return _retryWithToken(error, handler, newerToken);
    }

    // 요청 한도 초과 직후엔 갱신을 건너뛰고 세션을 유지한 채 원래 401을 전파한다.
    if (DioClient._isRefreshCoolingDown) {
      return handler.next(error);
    }

    // refresh 진행 중이면 완료될 때까지 대기 후 같은 결과를 공유
    if (DioClient._isRefreshing) {
      final completer = Completer<_RefreshResult>();
      DioClient._refreshWaiters.add(completer);
      await _applyRefreshResult(error, handler, await completer.future);
      return;
    }

    DioClient._isRefreshing = true;
    var result = const _RefreshResult.transientFailure();
    try {
      result = await DioClient._refreshAccessToken();
    } on DioException catch (e) {
      if (e.response?.statusCode == _httpTooManyRequests) {
        DioClient._sinceRefreshRateLimited = Stopwatch()..start();
      }
      // 타임아웃·연결오류·429·5xx는 세션 유지, 정지는 안내 후 로그아웃,
      // 그 외(401/400 등)는 만료로 간주
      result = _isTransientRefreshFailure(e)
          ? const _RefreshResult.transientFailure()
          : _isUserBannedResponse(e.response?.data)
              ? const _RefreshResult.userBanned()
              : const _RefreshResult.sessionExpired();
    } catch (_) {
      // accessToken 누락 등 예상 못 한 응답 형태 — 만료로 간주
      result = const _RefreshResult.sessionExpired();
    } finally {
      DioClient._isRefreshing = false;
      final waiters = List<Completer<_RefreshResult>>.of(
        DioClient._refreshWaiters,
      );
      DioClient._refreshWaiters.clear();
      for (final c in waiters) {
        c.complete(result);
      }
    }

    await _applyRefreshResult(error, handler, result);
  }

  /// 저장된 액세스 토큰이 요청에 쓴 것과 다르면 그 토큰, 같거나 없으면 null.
  Future<String?> _tokenNewerThan(RequestOptions options) async {
    final sent = options.headers['Authorization'];
    if (sent == null) return null;
    final current = await TokenStore.readAccessToken();
    if (current == null || current.isEmpty) return null;
    return sent == 'Bearer $current' ? null : current;
  }

  /// 토큰 갱신 결과에 따라 재시도 / 세션 유지 / 세션 만료 정리를 수행한다.
  Future<void> _applyRefreshResult(
    DioException error,
    ErrorInterceptorHandler handler,
    _RefreshResult result,
  ) async {
    switch (result.kind) {
      case _RefreshResultKind.refreshed:
        DioClient._sessionExpiryInFlight = null;
        await _retryWithToken(error, handler, result.token!);
      case _RefreshResultKind.transientFailure:
        // 리프레시 토큰은 여전히 유효할 수 있음 — 세션을 유지하고 원래 401을
        // 전파해 호출부/다음 요청이 재시도하도록 둔다.
        handler.next(error);
      case _RefreshResultKind.sessionExpired:
        await (DioClient._sessionExpiryInFlight ??=
            DioClient._handleSessionExpiry());
        handler.next(error);
      case _RefreshResultKind.userBanned:
        await (DioClient._sessionExpiryInFlight ??=
            DioClient._handleSessionExpiry(banned: true));
        handler.next(error);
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
    // 네트워크 에러 + 메모리 캐시도 없을 때 → SharedPreferences에서 복구
    if (_isNetworkError(error) && _isCacheable(error.requestOptions)) {
      final url = error.requestOptions.uri.toString();
      final cached = await ApiCacheStore.get(url);
      if (cached != null) {
        return handler.resolve(Response(
          requestOptions: error.requestOptions,
          data: cached,
          statusCode: 200,
          extra: const {'fromCache': true},
        ));
      }
    }
    handler.next(error);
  }
}
