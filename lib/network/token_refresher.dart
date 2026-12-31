import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../auth/token_store.dart';
import '../common/util/dio_error_helper.dart';
import 'api_error_code.dart';

const _httpTooManyRequests = 429;
const _bearerPrefix = 'Bearer ';

enum _RefreshResultKind { refreshed, transientFailure, sessionExpired, userBanned }

/// 토큰 갱신 시도의 결과. 동시에 401을 받은 다른 요청들도 이 값을 공유한다.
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

/// 401을 받은 요청을 다시 보낼 액세스 토큰을 마련한다. 갱신 중복 방지, 요청 한도 대기,
/// 되살릴 수 없는 세션의 정리까지 맡는다.
class TokenRefresher {
  TokenRefresher({
    required Dio dio,
    required Future<void> Function({required bool banned}) onSessionEnded,
    this.rateLimitCooldown = defaultRateLimitCooldown,
  })  : _dio = dio,
        _onSessionEnded = onSessionEnded;

  /// 서버 갱신 버킷(TokenRefreshRateLimiter, 10분 30회)이 토큰 하나를 다시 채우는 간격.
  static const defaultRateLimitCooldown = Duration(seconds: 20);

  /// 갱신이 429를 받은 뒤 다시 시도하지 않고 기다리는 시간.
  final Duration rateLimitCooldown;

  /// 인터셉터가 없는 Dio — 갱신 요청의 401이 다시 갱신을 부르지 않아야 한다.
  final Dio _dio;

  /// 세션을 되살릴 수 없어 토큰을 지운 뒤 호출한다. [banned]는 계정 정지 여부.
  final Future<void> Function({required bool banned}) _onSessionEnded;

  // 진행 중인 갱신 — 동시에 401을 받은 요청들이 결과를 공유한다.
  Future<_RefreshResult>? _refreshInFlight;

  // 리프레시 토큰까지 무효일 때의 세션 정리(토큰 삭제 + 로그인 화면 이동)를
  // 동시 다발 401에 대해 한 번만 수행하기 위한 in-flight 가드.
  // 가드가 걸려 있는 동안엔 갱신 자체를 건너뛰므로, 새 세션이 시작될 때
  // [markSessionStarted]로 반드시 풀어야 한다 — 안 풀면 재로그인한 세션의
  // 액세스 토큰이 만료된 뒤 401이 갱신 없이 그대로 새어 나간다.
  Future<void>? _sessionCleanup;

  // 갱신이 429를 받으면 [rateLimitCooldown] 동안 갱신을 다시 시도하지 않는다.
  // 요청 한도는 IP 단위라, 401마다 곧장 다시 갱신하면 이미 찬 버킷을 계속 두드려 한도가
  // 풀리지 않는다. 세션과 무관한 제한이라 재로그인([markSessionStarted])으로 풀지 않는다.
  // 기기 시계 변경에 흔들리지 않도록 경과 시간(Stopwatch)으로 잰다.
  Stopwatch? _sinceRateLimited;

  bool get _isCoolingDown {
    final elapsed = _sinceRateLimited?.elapsed;
    return elapsed != null && elapsed < rateLimitCooldown;
  }

  /// 로그인으로 새 토큰을 저장했을 때 호출 — 이전 세션의 정리 가드를 해제한다.
  void markSessionStarted() => _sessionCleanup = null;

  /// 401을 받은 [request]를 다시 보낼 액세스 토큰. null이면 재시도하지 말고 원래
  /// 401을 그대로 전파한다. 세션이 끝났으면 정리까지 마친 뒤 null을 반환한다.
  Future<String?> tokenForRetry(RequestOptions request) async {
    final sent = _sentToken(request);
    try {
      if (sent == null && !await _hasRefreshToken()) return null;
      // 이미 세션 정리가 진행/완료된 상태
      if (_sessionCleanup != null) return null;

      final token = await _tokenNewerThan(sent) ?? await _refreshedToken();
      return token != null && _isSameAccount(sent, token) ? token : null;
    } on PlatformException catch (e) {
      // 보안 저장소를 잠시 못 읽은 것뿐이다 — 세션은 그대로 두고 다음 401에 다시 시도한다.
      debugPrint('[TokenRefresher] 보안 저장소 읽기 실패: ${e.code}');
      return null;
    }
  }

  static String? _sentToken(RequestOptions request) {
    final header = request.headers['Authorization'] as String?;
    return header != null && header.startsWith(_bearerPrefix)
        ? header.substring(_bearerPrefix.length)
        : header;
  }

  /// Authorization 헤더 없이 나간 요청의 401은 "이 엔드포인트는 인증이 필요"라는 뜻일
  /// 뿐 세션 문제가 아니다. 저장된 리프레시 토큰도 없으면(= 비로그인 게스트) 세션
  /// 정리(강제 로그아웃, API 캐시 삭제)를 태우지 않아야 한다 — 게스트 둘러보기 화면이
  /// 실수로 계정 전용 엔드포인트를 호출해도 캐시가 통째로 날아가지 않게 하는 방어선.
  /// 헤더는 없지만 리프레시 토큰은 있는 드문 경우엔 갱신해 세션 복구 기회를 남긴다.
  static Future<bool> _hasRefreshToken() async =>
      (await TokenStore.readRefreshToken())?.isNotEmpty ?? false;

  /// 요청이 나간 뒤 다른 요청이 이미 갱신해 둔 토큰. 없으면 null.
  static Future<String?> _tokenNewerThan(String? sent) async {
    if (sent == null) return null;
    final current = await TokenStore.readAccessToken();
    if (current == null || current.isEmpty || current == sent) return null;
    return current;
  }

  /// 두 토큰의 주인이 다르다고 확인되면 false — 로그아웃 뒤 다른 계정으로 로그인한
  /// 다음 이전 계정 요청의 401이 늦게 도착하면, 그 요청(좋아요·글쓰기 등)을 새 계정의
  /// 이름으로 다시 보내면 안 된다. 주인을 읽을 수 없는 토큰은 막지 않는다.
  static bool _isSameAccount(String? sent, String token) {
    if (sent == null) return true;
    final sentOwner = TokenStore.parseJwtSub(sent);
    final owner = TokenStore.parseJwtSub(token);
    return sentOwner == null || owner == null || sentOwner == owner;
  }

  /// 토큰을 갱신한다. 실패하면 null — 세션이 끝났으면 정리까지 마친다.
  Future<String?> _refreshedToken() async {
    if (_isCoolingDown) return null;

    final result = await (_refreshInFlight ??= _refresh().whenComplete(() {
      _refreshInFlight = null;
    }));
    switch (result.kind) {
      case _RefreshResultKind.refreshed:
        return result.token;
      case _RefreshResultKind.transientFailure:
        // 리프레시 토큰은 여전히 유효할 수 있음 — 세션을 유지한다.
        return null;
      case _RefreshResultKind.sessionExpired:
        await (_sessionCleanup ??= _endSession(banned: false));
        return null;
      case _RefreshResultKind.userBanned:
        await (_sessionCleanup ??= _endSession(banned: true));
        return null;
    }
  }

  Future<_RefreshResult> _refresh() async {
    try {
      final refreshToken = await TokenStore.readRefreshToken();
      if (refreshToken == null || refreshToken.isEmpty) {
        return const _RefreshResult.sessionExpired();
      }
      final (:result, :newRefreshToken) = await _requestRefresh(refreshToken);

      // 응답을 기다리는 사이 로그아웃했거나 다른 계정으로 로그인했으면 결과를 버린다 —
      // 성공을 저장하면 끝난 세션이 되살아나고, 실패를 적용하면 새 세션이 끊긴다.
      if (await TokenStore.readRefreshToken() != refreshToken) {
        return const _RefreshResult.transientFailure();
      }

      final accessToken = result.token;
      if (accessToken != null) {
        // 리프레시 토큰을 먼저 저장한다 — 둘 중 하나만 저장돼도 다음 갱신이 가능하다.
        if (newRefreshToken != null) {
          await TokenStore.saveRefreshToken(newRefreshToken);
        }
        await TokenStore.saveAccessToken(accessToken);
      }
      return result;
    } on PlatformException catch (e) {
      debugPrint('[TokenRefresher] 보안 저장소 접근 실패: ${e.code}');
      return const _RefreshResult.transientFailure();
    }
  }

  Future<({_RefreshResult result, String? newRefreshToken})> _requestRefresh(
    String refreshToken,
  ) async {
    try {
      final response = await _dio.post(
        '/auth/refresh',
        data: {'refreshToken': refreshToken},
      );
      return (
        result: _RefreshResult.refreshed(response.data['accessToken'] as String),
        newRefreshToken: response.data['refreshToken'] as String?,
      );
    } on DioException catch (e) {
      return (result: _failureOf(e), newRefreshToken: null);
    } catch (_) {
      // accessToken 누락 등 예상 못 한 응답 형태 — 만료로 간주
      return (
        result: const _RefreshResult.sessionExpired(),
        newRefreshToken: null,
      );
    }
  }

  /// 타임아웃·연결오류·요청 한도 초과·서버 5xx는 리프레시 토큰이 여전히 유효할 수
  /// 있으므로 세션을 유지하고, 정지는 안내 후 로그아웃, 그 외(401/400 등)는 만료로 본다.
  /// 429는 토큰과 무관한 IP 단위 제한이다 — 공유 IP(CGNAT)에 사람이 몰리는 현장에서
  /// 만료로 취급하면 멀쩡한 사용자가 강제 로그아웃된다.
  _RefreshResult _failureOf(DioException e) {
    final status = e.response?.statusCode;
    if (status == _httpTooManyRequests) {
      _sinceRateLimited = Stopwatch()..start();
      return const _RefreshResult.transientFailure();
    }
    if (isOffline(e) || (status != null && status >= 500)) {
      return const _RefreshResult.transientFailure();
    }
    return ApiErrorCode.matches(e.response?.data, ApiErrorCode.userBanned)
        ? const _RefreshResult.userBanned()
        : const _RefreshResult.sessionExpired();
  }

  /// [banned]면 만료 대신 정지 안내로 끝낸다 — 갱신 단계에서 정지가 드러난 경우 아무
  /// 설명 없이 로그인 화면으로 떨어뜨리지 않기 위해.
  Future<void> _endSession({required bool banned}) async {
    try {
      await TokenStore.clear();
      await _onSessionEnded(banned: banned);
    } catch (e) {
      // 정리 실패 시 다음 401에서 재시도할 수 있도록 가드를 해제한다.
      _sessionCleanup = null;
      debugPrint('[TokenRefresher] session cleanup failed: $e');
    }
  }
}
